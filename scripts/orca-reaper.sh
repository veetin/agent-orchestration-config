#!/usr/bin/env bash
# orca-reaper.sh — stops Orca workers that already finished or went idle.
#
# Runs on its own (cron/systemd), independent of the bots and without using
# AI quota. By default it is a SIMULATION: it only shows what it would stop.
# Use --apply to actually stop.
#
#   orca-reaper.sh                 simulation
#   orca-reaper.sh --apply         stop the workers found
#   orca-reaper.sh --report        only show memory and workers, decide nothing
#
# Rules (adjustable through environment variables):
#   - settled worker (reclaimable / done / failed …) → release right away
#     (Orca auto-releases ~2 min after worker_done; this is the backstop).
#   - released / retained / release_pending → ignored.
#   - idle status (idle/waiting/stalled) with no activity for more than
#     ORCA_IDLE_MIN minutes (default 20) → stop.
#   - any worker running for more than ORCA_MAX_HOURS hours (default 3)
#       → stop (probably hung).
#   - if free RAM drops below ORCA_MIN_FREE_MB (default 2048), the idle
#     limit becomes 5 minutes.
#
# ADJUST after phase 1 of VALIDATION.md:
#   ORCA_LIST_CMD  command that lists the workers as JSON
#   ORCA_RELEASE_CMD  command that releases a settled worker; {id} = worker/dispatch id
#   ORCA_STOP_CMD     command that stops a running worker; {id} = worker/dispatch id
# JSON field names (id, status, times) are read tolerantly; check with
# --report and adjust the jq below if needed.
#
# Log: ~/.orca/reaper.log

set -uo pipefail

LIST_CMD="${ORCA_LIST_CMD:-orca-ide orchestration worker-list --environment local --json}"
# Settled workers are released (output archived, terminal freed); running
# idle/hung ones are stopped. CHECK the flags with --help (phase 1).
RELEASE_CMD="${ORCA_RELEASE_CMD:-orca-ide orchestration worker-release --dispatch {id} --json}"
STOP_CMD="${ORCA_STOP_CMD:-orca-ide orchestration worker-stop --dispatch {id} --json}"
IDLE_MIN="${ORCA_IDLE_MIN:-20}"
MAX_HOURS="${ORCA_MAX_HOURS:-3}"
MIN_FREE_MB="${ORCA_MIN_FREE_MB:-2048}"
LOG="${ORCA_REAPER_LOG:-$HOME/.orca/reaper.log}"
MODE="${1:-dry}"

mkdir -p "$(dirname "$LOG")"
log() { echo "$(date -Iseconds) $*" | tee -a "$LOG"; }

free_mb=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 999999)
if (( free_mb < MIN_FREE_MB )); then
  IDLE_MIN=5
  log "Low RAM: ${free_mb} MB free (< ${MIN_FREE_MB}); idle limit lowered to 5 min"
fi

json=$(eval "$LIST_CMD" 2>/dev/null) || { log "ERROR: could not list workers ($LIST_CMD)"; exit 1; }

# Normalize to: id, status, last activity (epoch), started (epoch), label
workers=$(jq -c --argjson now "$(date +%s)" '
  def arr: if type=="array" then . elif (.workers? | type)=="array" then .workers
           elif (.data? | type)=="array" then .data else [] end;
  def ts(x): (x // null) | if . == null then null
             elif type=="number" then (if . > 100000000000 then ./1000|floor else . end)
             else (sub("\\.[0-9]+";"") | sub("Z$";"+00:00") | try (strptime("%Y-%m-%dT%H:%M:%S%z")|mktime) catch null) end;
  arr[] | {
    id: (.dispatchId // .dispatch_id // .id // .workerId // .worker_id // .handle),
    status: ((.terminalState // .resource.terminalState // .resource.state // .status // .state // "unknown") | ascii_downcase),
    last: ts(.lastActivityAt // .last_activity_at // .updatedAt // .updated_at),
    started: ts(.startedAt // .started_at // .createdAt // .created_at),
    label: (.spec // .title // .name // .worktree // "" | tostring | .[0:60])
  } | select(.id != null)' <<<"$json" 2>/dev/null)

if [[ "$MODE" == "--report" ]]; then
  echo "Free RAM: ${free_mb} MB"
  echo "Workers:"; [[ -n "$workers" ]] && jq -r '"  \(.id)  \(.status)  \(.label)"' <<<"$workers" || echo "  (none)"
  echo; echo "Processes using the most memory:"
  ps -eo pid,rss,etime,comm --sort=-rss 2>/dev/null | head -n 11 | awk 'NR==1{print "  " $0; next}{printf "  %s %d MB %s %s\n",$1,$2/1024,$3,$4}'
  exit 0
fi

now=$(date +%s); stopped=0; candidates=0
while IFS= read -r w; do
  [[ -z "$w" ]] && continue
  id=$(jq -r .id <<<"$w"); st=$(jq -r .status <<<"$w")
  last=$(jq -r '.last // empty' <<<"$w"); started=$(jq -r '.started // empty' <<<"$w")
  label=$(jq -r .label <<<"$w"); reason=""

  case "$st" in
    released|retained|release_pending) continue ;;   # already handled by Orca
    reclaimable|release_unknown|done|completed|complete|finished|failed|error|errored|cancelled|canceled|exited)
      reason="finished ($st)" ;;
    idle|waiting|stalled|paused)
      if [[ -n "$last" ]] && (( (now - last) / 60 >= IDLE_MIN )); then
        reason="idle for $(( (now - last) / 60 )) min"
      fi ;;
  esac
  if [[ -z "$reason" && -n "$started" ]] && (( (now - started) / 3600 >= MAX_HOURS )); then
    reason="running for $(( (now - started) / 3600 ))h (limit ${MAX_HOURS}h)"
  fi
  [[ -z "$reason" ]] && continue

  candidates=$((candidates + 1))
  if [[ "$MODE" == "--apply" ]]; then
    case "$reason" in finished*) tmpl="$RELEASE_CMD" ;; *) tmpl="$STOP_CMD" ;; esac
    cmd="${tmpl//\{id\}/$id}"
    if eval "$cmd" >/dev/null 2>&1; then
      stopped=$((stopped + 1)); case "$reason" in finished*) verb=RELEASED ;; *) verb=STOPPED ;; esac; log "$verb $id [$reason] $label"
    else
      log "FAILED to stop $id [$reason] ($cmd)"
    fi
  else
    log "SIMULATION would stop $id [$reason] $label"
  fi
done <<<"$workers"

log "done: ${candidates} candidate(s), ${stopped} stopped, free RAM ${free_mb} MB, mode ${MODE}"
