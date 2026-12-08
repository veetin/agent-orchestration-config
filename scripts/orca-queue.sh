#!/usr/bin/env bash
# orca-queue.sh — bot queues (refiner, CTO devs, QA) with a fixed order.
#
# Bots do NOT decide the order: they call this script.
#
#   orca-queue.sh active refine            number of issues in orca:refining (all owners)
#   orca-queue.sh marker <class>           hidden marker line for the "queued" comment
#   orca-queue.sh list <queue>             ordered queue (JSON, one line per item)
#   orca-queue.sh next <queue>             first item (JSON) or empty
#   orca-queue.sh served <queue> <owner/repo>   record that the repo was served
#
# Queues and labels:
#   refine → issues with  orca:queue-refine
#   dev    → issues with  orca:queued        (CTO queue)
#   qa     → PRs    with  orca:queue-qa
#
# Order (most important first):
#   1. class   (label orca:urgent always becomes "urgent")
#        refine: urgent > resplit > reply > normal
#        dev:    urgent > retry > unblocked > normal
#        qa:     urgent > retry > normal
#   2. priority: orca:priority-high (or p0*/p1*) > medium (no label, p2*)
#                > orca:priority-low (or p3*)
#   3. time it entered the queue (from the marker; oldest first)
#   4. repo served longest ago (tie-break)
#   With ORCA_QUEUE_FAIR=1, item 4 goes before item 3 (rotates between repos).
#
# Marker format (hidden comment the bots post when queuing):
#   <!-- orca-queue: class=<class> entered=<UTC ISO time> -->
#
# Config:
#   ORCA_OWNERS="veetin Clickpto"   users/orgs to search
#   ORCA_QUEUE_STATE=~/.orca/queue  where "last served" per repo is stored
# Requires: gh (authenticated), jq.

set -uo pipefail

# ADJUST: owners (user/org) of the repos in the flow, space separated
OWNERS="${ORCA_OWNERS:-veetin Clickpto}"
STATE="${ORCA_QUEUE_STATE:-$HOME/.orca/queue}"
FAIR="${ORCA_QUEUE_FAIR:-0}"
GH="${ORCA_GH:-gh}"

die() { echo "$*" >&2; exit 2; }
[[ -n "$OWNERS" ]] || die "set ORCA_OWNERS (e.g. export ORCA_OWNERS=\"veetin Clickpto\")"

label_of() {
  case "$1" in
    refine) echo "orca:queue-refine" ;;
    dev)    echo "orca:queued" ;;
    qa)     echo "orca:queue-qa" ;;
    *) die "unknown queue: $1 (refine|dev|qa)" ;;
  esac
}
kind_of() { [[ "$1" == "qa" ]] && echo prs || echo issues; }

class_rank() { # class_rank <queue> <class>
  case "$1:$2" in
    *:urgent) echo 0 ;;
    refine:resplit|dev:retry|qa:retry) echo 1 ;;
    refine:reply|dev:unblocked) echo 2 ;;
    *) echo 3 ;;
  esac
}

search() { # search <issues|prs> <label>
  local o out="[]" r
  for o in $OWNERS; do
    r=$($GH search "$1" --owner "$o" --label "$2" --state open --limit 100 \
         --json number,repository,labels,url,title,updatedAt 2>/dev/null) || r="[]"
    out=$(jq -c --argjson a "$out" --argjson b "${r:-[]}" -n '$a + $b')
  done
  echo "$out"
}

marker_of() { # marker_of <owner/repo> <number> → "class entered" from the last marker
  $GH api "repos/$1/issues/$2/comments?per_page=100" 2>/dev/null |
    jq -r '[.[] | .body | capture("<!-- orca-queue: class=(?<c>[a-z]+) entered=(?<t>[0-9TZ:+-]+) -->")]
           | last | if . then "\(.c) \(.t)" else empty end' 2>/dev/null
}

last_served() { # epoch of the repo's last service in this queue (0 if never)
  local f="$STATE/$1/$(echo "$2" | tr '/' '_')"
  [[ -f "$f" ]] && cat "$f" || echo 0
}

to_epoch() { date -d "$1" +%s 2>/dev/null || echo 0; }

list_queue() {
  local q="$1" label kind items
  label=$(label_of "$q"); kind=$(kind_of "$q")
  items=$(search "$kind" "$label")
  jq -c '.[]' <<<"$items" | while IFS= read -r it; do
    repo=$(jq -r '.repository.nameWithOwner // .repository.fullName // (.repository.owner.login + "/" + .repository.name)' <<<"$it")
    num=$(jq -r .number <<<"$it")
    labels=$(jq -c '[.labels[].name]' <<<"$it")
    read -r cls entered <<<"$(marker_of "$repo" "$num")"
    cls="${cls:-normal}"
    [[ -z "${entered:-}" ]] && entered=$(jq -r .updatedAt <<<"$it")
    jq -e 'index("orca:urgent")' <<<"$labels" >/dev/null && cls="urgent"
    prio=$(jq -r 'if any(.[]; .=="orca:priority-high" or test("^p[01]([^0-9]|$)")) then 0
                  elif any(.[]; .=="orca:priority-low" or test("^p3([^0-9]|$)")) then 2
                  else 1 end' <<<"$labels")
    jq -nc --arg repo "$repo" --argjson n "$num" --arg url "$(jq -r .url <<<"$it")" \
      --arg title "$(jq -r .title <<<"$it")" --arg cls "$cls" \
      --argjson cr "$(class_rank "$q" "$cls")" --argjson pr "$prio" \
      --arg entered "$entered" --argjson ee "$(to_epoch "$entered")" \
      --argjson ls "$(last_served "$q" "$repo")" \
      '{repo:$repo, number:$n, url:$url, title:$title, class:$cls, priority:(["high","medium","low"][$pr]),
        entered:$entered, _k:[$cr,$pr,$ee,$ls]}'
  done | jq -sc --argjson fair "$FAIR" '
      sort_by(if $fair == 1 then [._k[0], ._k[1], ._k[3], ._k[2]] else ._k end)
      | to_entries | map(.value + {position: (.key + 1)} | del(._k)) | .[]'
}

case "${1:-}" in
  active)
    [[ "${2:-}" == "refine" ]] || die "usage: active refine"
    search issues "orca:refining" | jq 'length' ;;
  marker)
    c="${2:?class}"; echo "<!-- orca-queue: class=$c entered=$(date -u +%Y-%m-%dT%H:%M:%SZ) -->" ;;
  list) list_queue "${2:?queue: refine|dev|qa}" ;;
  next) list_queue "${2:?queue: refine|dev|qa}" | head -n1 ;;
  served)
    q="${2:?queue}"; r="${3:?owner/repo}"; label_of "$q" >/dev/null
    mkdir -p "$STATE/$q"; date +%s >"$STATE/$q/$(echo "$r" | tr '/' '_')"; echo ok ;;
  *) sed -n '2,37p' "$0"; exit 2 ;;
esac
