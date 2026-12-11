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
#   - GitHub files → dist/github/, ready to copy into each repository: the issue
#     template (from github/ISSUE_TEMPLATE/orca.yml.tmpl) and the Action with
#     the bot mentions filled into its top-level env block
#
# Bot names and the mention format come from config/bots.env: the
# {{REFINER}}, {{CTO}} and {{QA}} tokens are replaced with
# "<ORCA_MENTION_PREFIX> <short name>" (e.g. "@orca-bots killua-refiner").
#
# The bots must already exist in Orca (create them on screen: Bots → +). A bot
# whose folder does not exist is skipped with a warning.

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

[[ -f "$SRC/config/bots.env" ]] || { echo "ERROR: config/bots.env not found"; exit 1; }
# shellcheck disable=SC1091
source "$SRC/config/bots.env"
: "${ORCA_MENTION_PREFIX:?set ORCA_MENTION_PREFIX in config/bots.env}"
: "${BOT_REFINER:?}" "${BOT_CTO:?}" "${BOT_QA:?}"

declare -A NAME=(
  [refiner]="$BOT_REFINER_DIR"
  [cto]="$BOT_CTO_DIR"
  [qa]="$BOT_QA_DIR"
)

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
render() { # render <from> <to>: replace the mention tokens
  sed -e "s|{{REFINER}}|$ORCA_MENTION_PREFIX $BOT_REFINER|g" \
      -e "s|{{CTO}}|$ORCA_MENTION_PREFIX $BOT_CTO|g" \
      -e "s|{{QA}}|$ORCA_MENTION_PREFIX $BOT_QA|g" "$1" >"$2"
}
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
echo "Mentions: $ORCA_MENTION_PREFIX $BOT_REFINER | $ORCA_MENTION_PREFIX $BOT_CTO | $ORCA_MENTION_PREFIX $BOT_QA"
[[ -d "$ORCA" ]] || { echo "ERROR: $ORCA does not exist. Is Orca installed?"; exit 1; }

missing=()
for role in refiner cto qa; do
  dir="$BOTS/${NAME[$role]}"
  echo "Bot $role ($dir):"
  if [[ ! -d "$dir" ]]; then
    echo "  ! missing — create bot '${NAME[$role]}' in Orca and run again"
    missing+=("${NAME[$role]}"); continue
  fi
  render "$SRC/bots/$role/SOUL.md" "$TMP/SOUL-$role.md"
  if [[ -f "$dir/SOUL.md" ]] && ! cmp -s "$TMP/SOUL-$role.md" "$dir/SOUL.md"; then
    run cp "$dir/SOUL.md" "$dir/SOUL.md.bak-$STAMP"
    echo "  backup: SOUL.md.bak-$STAMP"
  fi
  put "$TMP/SOUL-$role.md" "$dir/SOUL.md"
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

echo "GitHub files (copy these into each repository):"
mkdir -p "$SRC/dist/github/ISSUE_TEMPLATE" "$SRC/dist/github/workflows"
render "$SRC/github/ISSUE_TEMPLATE/orca.yml.tmpl" "$SRC/dist/github/ISSUE_TEMPLATE/orca.yml"
# The Action keeps the mentions in its top-level env block; fill them in.
sed -e "s|\"@orca-bots CHANGE-ME-refiner\"|\"$ORCA_MENTION_PREFIX $BOT_REFINER\"|" \
    -e "s|\"@orca-bots CHANGE-ME-cto\"|\"$ORCA_MENTION_PREFIX $BOT_CTO\"|" \
    "$SRC/github/workflows/orca-label-trigger.yml" >"$SRC/dist/github/workflows/orca-label-trigger.yml"
for f in ISSUE_TEMPLATE/orca.yml workflows/orca-label-trigger.yml; do
  if grep -q '{{REFINER}}\|{{CTO}}\|{{QA}}\|"@orca-bots CHANGE-ME' "$SRC/dist/github/$f"; then
    echo "ERROR: unfilled mention left in dist/github/$f (check config/bots.env)"; exit 1
  fi
  echo "  → dist/github/$f"
done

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
