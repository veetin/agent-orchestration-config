#!/usr/bin/env bash
# install.sh — copia a configuração deste repositório para o Orca (~/.orca).
#
#   ./install.sh             instala/atualiza
#   ./install.sh --dry-run   só mostra o que faria
#   ./install.sh --force-models   sobrescreve também ~/.orca/orca-models.json
#
# O que faz:
#   - SOUL.md de cada bot → ~/.orca/bots/<bot>/SOUL.md (com backup do atual)
#   - prompts dos workers → ~/.orca/bots/cto/workers e ~/.orca/bots/qa/workers
#   - scripts → ~/.orca/bots/<bot>/scripts (cada bot recebe os que usa)
#   - config/orca-models.json → ~/.orca/orca-models.json  (só se não existir,
#     para não apagar suas escolhas de modelo; use --force-models)
#   - scripts/orca-reaper.sh → ~/.orca/orca-reaper.sh
#
# Os bots precisam já existir no Orca (crie pela tela: Bots → +). Bot que não
# existe é pulado com aviso. Se seus bots têm outros nomes de pasta, use:
#   ORCA_BOT_REFINADOR=meu-refinador ORCA_BOT_CTO=... ORCA_BOT_QA=... ./install.sh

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
    *) echo "opção desconhecida: $a" >&2; exit 2 ;;
  esac
done

declare -A NAME=(
  [refinador]="${ORCA_BOT_REFINADOR:-refinador}"
  [cto]="${ORCA_BOT_CTO:-cto}"
  [qa]="${ORCA_BOT_QA:-qa}"
)
declare -A SCRIPTS=(
  [refinador]="orca-queue.sh"
  [cto]="orca-quota.sh orca-queue.sh"
  [qa]="orca-quota.sh orca-queue.sh"
)
declare -A WORKERS=(
  [refinador]=""
  [cto]="dev.md senior.md"
  [qa]="qa.md"
)

STAMP="$(date +%Y%m%d-%H%M%S)"
run() { if (( DRY )); then echo "  [dry-run] $*"; else "$@"; fi; }
put() { # put <origem> <destino> [modo]
  local from="$1" to="$2" mode="${3:-644}"
  if [[ -f "$to" ]] && cmp -s "$from" "$to"; then echo "  = $to (igual)"; return; fi
  run mkdir -p "$(dirname "$to")"
  run install -m "$mode" "$from" "$to"
  echo "  → $to"
}

echo "Orca em: $ORCA"
[[ -d "$ORCA" ]] || { echo "ERRO: $ORCA não existe. O Orca está instalado?"; exit 1; }

missing=()
for role in refinador cto qa; do
  dir="$BOTS/${NAME[$role]}"
  echo "Bot $role ($dir):"
  if [[ ! -d "$dir" ]]; then
    echo "  ! não existe — crie o bot '${NAME[$role]}' no Orca e rode de novo"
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

echo "Configuração de modelos:"
if [[ -f "$ORCA/orca-models.json" && $FORCE_MODELS -eq 0 ]]; then
  echo "  = $ORCA/orca-models.json mantido (suas escolhas). Use --force-models para sobrescrever."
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
  echo "Faltam bots: ${missing[*]}. Crie no Orca e rode ./install.sh de novo."
fi
echo "Lembretes:"
echo "  - SOUL.md alterado vale para conversas NOVAS do bot."
echo "  - Agente/modelo dos bots é escolhido na tela do Orca, não aqui."
echo "  - Reaper no cron: */5 * * * * $ORCA/orca-reaper.sh --apply >/dev/null 2>&1"
(( DRY )) && echo "(dry-run: nada foi alterado)"
exit 0
