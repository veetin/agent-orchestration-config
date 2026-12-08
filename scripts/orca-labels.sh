#!/usr/bin/env bash
# Creates (or updates) the Orca flow labels in a repository.
#
# Usage:
#   ./orca-labels.sh owner/repo                        # flow labels only
#   ./orca-labels.sh owner/repo apps/console apps/api  # + area:<folder> labels (monorepo)
#   ./orca-labels.sh owner/repo --remove               # remove the flow labels
#
# Needs gh authenticated with write access to the repo.
# Note: --force overwrites color/description of an existing label with the
# same name (e.g. area:console). Other labels in the repo are untouched.

set -euo pipefail

REPO="${1:?usage: orca-labels.sh owner/repo [area...] | --remove}"
shift || true

LABELS=(
  "orca|5319e7|Gate: issue enters the Orca agent flow"
  "orca:refining|c5def5|Refiner working on it"
  "orca:needs-info|fbca04|Waiting for a human answer on the issue"
  "orca:awaiting-approval|fbca04|Refinement ready, waiting for approval"
  "orca:approved|0e8a16|Approved by a human for development"
  "orca:queued|d4c5f9|Approved, waiting for a free dev or a free area"
  "orca:in-dev|1d76db|Dev implementing"
  "orca:in-qa|1d76db|QA validating"
  "orca:ready-to-merge|0e8a16|QA approved, PR waiting for human review"
  "orca:needs-human|b60205|Rejected on the 3rd attempt or stuck"
  "orca:attempt-1|ededed|1st attempt (dev)"
  "orca:attempt-2|ededed|2nd attempt (same dev)"
  "orca:attempt-3|ededed|3rd attempt (senior)"
  "orca:front|bfdadc|Frontend task"
  "orca:back|bfdadc|Backend task"
  "orca:complex|e99695|Marked complex by the refiner"
  "orca:awaiting-split|fbca04|Large task: split plan waiting for approval"
  "orca:epic|5319e7|Split into sub-issues; only tracks the children"
  "orca:blocked|d4c5f9|Sub-issue waiting for dependencies to be merged"
  "orca:queue-refine|d4c5f9|In the refiner queue (limit of 2 at a time)"
  "orca:queue-qa|d4c5f9|PR in the QA queue (limit of 2 at a time)"
  "orca:urgent|b60205|Jumps ahead in every queue"
  "orca:priority-high|d93f0b|High priority in the queues"
  "orca:priority-low|c2e0c6|Low priority in the queues"
)

if [[ "${1:-}" == "--remove" ]]; then
  for entry in "${LABELS[@]}"; do
    name="${entry%%|*}"
    gh label delete "$name" -R "$REPO" --yes 2>/dev/null && echo "removed: $name" || true
  done
  exit 0
fi

for entry in "${LABELS[@]}"; do
  IFS="|" read -r name color desc <<<"$entry"
  gh label create "$name" -R "$REPO" --color "$color" --description "$desc" --force
  echo "ok: $name"
done

# Area labels for monorepos (optional)
for area in "$@"; do
  gh label create "area:$area" -R "$REPO" --color "c2e0c6" --description "Subproject $area" --force
  echo "ok: area:$area"
done
