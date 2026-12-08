#!/usr/bin/env bash
# orca-reaper.sh — fecha workers do Orca que já terminaram ou ficaram ociosos.
#
# Roda sozinho (cron/systemd), sem depender dos bots e sem gastar cota de IA.
# Por padrão é SIMULAÇÃO: só mostra o que pararia. Use --apply para parar.
#
#   orca-reaper.sh                 simulação
#   orca-reaper.sh --apply         para os workers encontrados
#   orca-reaper.sh --report        só mostra memória e workers, não decide nada
#
# Regras (ajustáveis por variável de ambiente):
#   - status terminado (done/completed/finished/failed/error/cancelled)
#       → para na hora.
#   - status ocioso (idle/waiting/stalled) sem atividade há mais de
#     ORCA_IDLE_MIN minutos (padrão 20) → para.
#   - qualquer worker rodando há mais de ORCA_MAX_HOURS horas (padrão 3)
#       → para (trava provável).
#   - se a RAM livre cair abaixo de ORCA_MIN_FREE_MB (padrão 2048),
#     o idle passa a valer 5 minutos.
#
# AJUSTE depois da Fase 1 do roteiro:
#   ORCA_LIST_CMD  comando que lista os workers em JSON
#   ORCA_STOP_CMD  comando que para um worker; {id} vira o id do worker
# Os nomes de campo do JSON (id, status, horários) são lidos de forma
# tolerante; confira com --report e ajuste o jq abaixo se precisar.
#
# Log: ~/.orca/reaper.log

set -uo pipefail

LIST_CMD="${ORCA_LIST_CMD:-orca orchestration worker-list --json}"
STOP_CMD="${ORCA_STOP_CMD:-orca orchestration worker-stop --id {id} --json}"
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
  log "RAM baixa: ${free_mb} MB livres (< ${MIN_FREE_MB}); idle reduzido para 5 min"
fi

json=$(eval "$LIST_CMD" 2>/dev/null) || { log "ERRO: não consegui listar workers ($LIST_CMD)"; exit 1; }

# Normaliza para: id, status, last_activity (epoch), started (epoch), label
workers=$(jq -c --argjson now "$(date +%s)" '
  def arr: if type=="array" then . elif (.workers? | type)=="array" then .workers
           elif (.data? | type)=="array" then .data else [] end;
  def ts(x): (x // null) | if . == null then null
             elif type=="number" then (if . > 100000000000 then ./1000|floor else . end)
             else (sub("\\.[0-9]+";"") | sub("Z$";"+00:00") | try (strptime("%Y-%m-%dT%H:%M:%S%z")|mktime) catch null) end;
  arr[] | {
    id: (.id // .workerId // .worker_id // .handle),
    status: ((.status // .state // "unknown") | ascii_downcase),
    last: ts(.lastActivityAt // .last_activity_at // .updatedAt // .updated_at),
    started: ts(.startedAt // .started_at // .createdAt // .created_at),
    label: (.spec // .title // .name // .worktree // "" | tostring | .[0:60])
  } | select(.id != null)' <<<"$json" 2>/dev/null)

if [[ "$MODE" == "--report" ]]; then
  echo "RAM livre: ${free_mb} MB"
  echo "Workers:"; [[ -n "$workers" ]] && jq -r '"  \(.id)  \(.status)  \(.label)"' <<<"$workers" || echo "  (nenhum)"
  echo; echo "Processos que mais usam memória:"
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
    done|completed|complete|finished|failed|error|errored|cancelled|canceled|exited)
      reason="terminado ($st)" ;;
    idle|waiting|stalled|paused)
      if [[ -n "$last" ]] && (( (now - last) / 60 >= IDLE_MIN )); then
        reason="ocioso há $(( (now - last) / 60 )) min"
      fi ;;
  esac
  if [[ -z "$reason" && -n "$started" ]] && (( (now - started) / 3600 >= MAX_HOURS )); then
    reason="rodando há $(( (now - started) / 3600 ))h (limite ${MAX_HOURS}h)"
  fi
  [[ -z "$reason" ]] && continue

  candidates=$((candidates + 1))
  if [[ "$MODE" == "--apply" ]]; then
    cmd="${STOP_CMD//\{id\}/$id}"
    if eval "$cmd" >/dev/null 2>&1; then
      stopped=$((stopped + 1)); log "PAROU $id [$reason] $label"
    else
      log "FALHOU ao parar $id [$reason] ($cmd)"
    fi
  else
    log "SIMULAÇÃO pararia $id [$reason] $label"
  fi
done <<<"$workers"

log "fim: ${candidates} candidato(s), ${stopped} parado(s), RAM livre ${free_mb} MB, modo ${MODE}"
