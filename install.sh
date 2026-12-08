#!/usr/bin/env bash
# install.sh — copies this repository's configuration into Orca (~/.orca).
#
#   ./install.sh                 install/update
#   ./install.sh --dry-run       only show what it would do
#   ./install.sh --force-models  also overwrite ~/.orca/orca-models.json
#
# What it does:
#   - each bot's SOUL.md → ~/.orca/bots/<bot>/SOUL.md (backs up the current one)
#   - worker prompts → ~/.orca/bots/cto/workers and ~/.orca/bots/qa/workers
#   - scripts → ~/.orca/bots/<bot>/scripts (each bot gets the ones it uses)
#   - config/orca-models.json → ~/.orca/orca-models.json (only if missing, so
#     your model choices are kept; use --force-models)
#   - scripts/orca-reaper.sh → ~/.orca/orca-reaper.sh
#
# The bots must already exist in Orca (create them on screen: Bots → +). A bot
# that does not exist is skipped with a warning. If your bots use other
# folder names:
#   ORCA_BOT_REFINER=my-refiner ORCA_BOT_CTO=... ORCA_BOT_QA=... ./install.sh

set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
ORCA="${ORCA_HOME:-$HOME/.orca}"
BOTS="$ORCA/bots"
DRY=0; FORCE_MODELS=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --force-models) FORCE_MODELS=1 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

declare -A NAME=(
  [refiner]="${ORCA_BOT_REFINER:-refiner}"
  [cto]="${ORCA_BOT_CTO:-cto}"
  [qa]="${ORCA_BOT_QA:-qa}"
)
declare -A SCRIPTS=(
  [refiner]="orca-queue.sh"
  [cto]="orca-quota.sh orca-queue.sh"
  [qa]="orca-quota.sh orca-queue.sh"
)
declare -A WORKERS=(
  [refiner]=""
  [cto]="dev.md senior.md"
  [qa]="qa.md"
)

STAMP="$(date +%Y%m%d-%H%M%S)"
run() { if (( DRY )); then echo "  [dry-run] $*"; else "$@"; fi; }
put() { # put <from> <to> [mode]
  local from="$1" to="$2" mode="${3:-644}"
  if [[ -f "$to" ]] && cmp -s "$from" "$to"; then echo "  = $to (unchanged)"; return; fi
  run mkdir -p "$(dirname "$to")"
  run install -m "$mode" "$from" "$to"
  echo "  → $to"
}

echo "Orca at: $ORCA"
[[ -d "$ORCA" ]] || { echo "ERROR: $ORCA does not exist. Is Orca installed?"; exit 1; }

missing=()
for role in refiner cto qa; do
  dir="$BOTS/${NAME[$role]}"
  echo "Bot $role ($dir):"
  if [[ ! -d "$dir" ]]; then
    echo "  ! missing — create bot '${NAME[$role]}' in Orca and run again"
    missing+=("${NAME[$role]}"); continue
  fi
  if [[ -f "$dir/SOUL.md" ]] && ! cmp -s "$SRC/bots/$role/SOUL.md" "$dir/SOUL.md"; then
    run cp "$dir/SOUL.md" "$dir/SOUL.md.bak-$STAMP"
    echo "  backup: SOUL.md.bak-$STAMP"
  fi
  put "$SRC/bots/$role/SOUL.md" "$dir/SOUL.md"
  for w in ${WORKERS[$role]}; do put "$SRC/workers/$w" "$dir/workers/$w"; done
  for s in ${SCRIPTS[$role]}; do put "$SRC/scripts/$s" "$dir/scripts/$s" 755; done
done

echo "Model configuration:"
if [[ -f "$ORCA/orca-models.json" && $FORCE_MODELS -eq 0 ]]; then
  echo "  = $ORCA/orca-models.json kept (your choices). Use --force-models to overwrite."
else
  if [[ -f "$ORCA/orca-models.json" ]]; then
    run cp "$ORCA/orca-models.json" "$ORCA/orca-models.json.bak-$STAMP"
    echo "  backup: orca-models.json.bak-$STAMP"
  fi
  put "$SRC/config/orca-models.json" "$ORCA/orca-models.json"
fi

echo "Reaper:"
put "$SRC/scripts/orca-reaper.sh" "$ORCA/orca-reaper.sh" 755

echo
if (( ${#missing[@]} )); then
  echo "Missing bots: ${missing[*]}. Create them in Orca and run ./install.sh again."
fi
echo "Reminders:"
echo "  - A changed SOUL.md applies to the bot's NEW conversations."
echo "  - Bot agent/model is chosen on the Orca screen, not here."
echo "  - Reaper in cron: */5 * * * * $ORCA/orca-reaper.sh --apply >/dev/null 2>&1"
(( DRY )) && echo "(dry-run: nothing was changed)"
exit 0
