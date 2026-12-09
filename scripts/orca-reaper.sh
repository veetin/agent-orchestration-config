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
#   - workers still running are never touched here (worker-list has no
#     activity times; the CTO stops hung workers).
#   - --report also shows free RAM and the processes using the most memory.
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

LIST_CMD="${ORCA_LIST_CMD:-orca-ide orchestration worker-list --environment local --limit 100 --json}"
# Settled workers are released (output archived, terminal freed); running
# idle/hung ones are stopped. CHECK the flags with --help (phase 1).
RELEASE_CMD="${ORCA_RELEASE_CMD:-orca-ide orchestration worker-release --dispatch {id} --json}"
STOP_CMD="${ORCA_STOP_CMD:-orca-ide orchestration worker-stop --dispatch {id} --json}"
MIN_FREE_MB="${ORCA_MIN_FREE_MB:-2048}"
LOG="${ORCA_REAPER_LOG:-$HOME/.orca/reaper.log}"
MODE="${1:-dry}"

mkdir -p "$(dirname "$LOG")"
log() { echo "$(date -Iseconds) $*" | tee -a "$LOG"; }

free_mb=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 999999)
if (( free_mb < MIN_FREE_MB )); then
  log "WARNING low RAM: ${free_mb} MB free (< ${MIN_FREE_MB}). Check running workers with --report."
fi

json=$(eval "$LIST_CMD" 2>/dev/null) || { log "ERROR: could not list workers ($LIST_CMD)"; exit 1; }

# Real worker-list fields (Orca 1.4.295): dispatchId, state (ready|succeeded|
# failed…), outcome, liveness (live|exited), terminalState (active|retained|
# reclaimable|release_pending|release_unknown|released), autoReleaseAt.
# The list has no activity timestamps, so hung-worker detection stays with the
# CTO (45 min rule); this script releases SETTLED workers whose terminal is
# still held.
RELEASE_RETAINED="${ORCA_RELEASE_RETAINED:-1}"   # 1 = also release settled workers started with keptOpen
workers=$(jq -c '
  def arr: if type=="array" then . elif (.result.workers? | type)=="array" then .result.workers
           elif (.workers? | type)=="array" then .workers else [] end;
  arr[] | {
    id: (.dispatchId // .id),
    state: ((.state // "") | ascii_downcase),
    live: ((.liveness // "") | ascii_downcase),
    tstate: ((.terminalState // "") | ascii_downcase),
    label: (.workspace // "" | tostring | split("/") | last)
  } | select(.id != null)' <<<"$json" 2>/dev/null)

if [[ "$MODE" == "--report" ]]; then
  echo "Free RAM: ${free_mb} MB"
  echo "Workers:"; [[ -n "$workers" ]] && jq -r '"  \(.id)  state=\(.state) liveness=\(.live) terminal=\(.tstate)  \(.label)"' <<<"$workers" || echo "  (none)"
  echo; echo "Processes using the most memory:"
  ps -eo pid,rss,etime,comm --sort=-rss 2>/dev/null | head -n 11 | awk 'NR==1{print "  " $0; next}{printf "  %s %d MB %s %s\n",$1,$2/1024,$3,$4}'
  exit 0
fi

stopped=0; candidates=0
while IFS= read -r w; do
  [[ -z "$w" ]] && continue
  id=$(jq -r .id <<<"$w"); st=$(jq -r .state <<<"$w"); live=$(jq -r .live <<<"$w")
  ts=$(jq -r .tstate <<<"$w"); label=$(jq -r .label <<<"$w")
  case "$st" in succeeded|failed|cancelled|canceled|done|completed) settled=1 ;; *) settled=0 ;; esac
  [[ "$live" == "exited" ]] && settled=1
  (( settled )) || continue
  case "$ts" in
    released|release_pending|"") continue ;;
    retained) (( RELEASE_RETAINED )) || continue ;;
  esac
  reason="settled ($st, terminal $ts)"
  candidates=$((candidates + 1))
  if [[ "$MODE" == "--apply" ]]; then
    cmd="${RELEASE_CMD//\{id\}/$id}"
    if eval "$cmd" >/dev/null 2>&1; then
      stopped=$((stopped + 1)); log "RELEASED $id [$reason] $label"
    else
      log "FAILED to release $id [$reason] ($cmd)"
    fi
  else
    log "SIMULATION would release $id [$reason] $label"
  fi
done <<<"$workers"

log "done: ${candidates} candidate(s), ${stopped} released, free RAM ${free_mb} MB, mode ${MODE}"
