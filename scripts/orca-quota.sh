#!/usr/bin/env bash
# orca-quota.sh — escolhe agente/modelo de cada WORKER pelo papel, com fallback.
#
# Os modelos NÃO estão aqui: ficam em ~/.orca/orca-models.json (perfis e
# papéis). Edite aquele arquivo para trocar modelos; este script só decide.
#
#   orca-quota.sh pick <papel>       rota escolhida (JSON). Papéis: os do perfil
#                                    ativo (padrão: dev-front, dev-back,
#                                    dev-back-2, senior, qa)
#   orca-quota.sh status             % usado de cada provedor (JSON)
#   orca-quota.sh perfil             mostra o perfil ativo e os disponíveis
#   orca-quota.sh perfil <nome>      troca o perfil ativo (ex.: economia)
#   orca-quota.sh mark devin         registra 1 uso PAGO do Devin hoje
#
# Saída de pick:
#   {"papel":"dev-back","perfil":"padrao","provider":"agy","agent":"agy",
#    "model":"claude-sonnet-5.5","teto_diario":false,
#    "reason":"claude 96% >= 95%","warn":["claude"]}
#
# Regras:
#   - Provedor com uso >= pular_acima_de_pct é pulado.
#   - Uso desconhecido (null) conta como disponível (o fallback reativo
#     cobre).
#   - Entrada com teto_diario=true só vale se os usos pagos do Devin hoje
#     estão abaixo de devin_usos_pagos_por_dia. teto_diario=false nunca
#     é pulada pelo teto.
#   - "warn" lista provedores >= avisar_acima_de_pct.
#
# Teste sem gastar: ORCA_QUOTA_FORCE_claude=99 orca-quota.sh pick dev-back
# Requer: bash, jq, curl.

set -uo pipefail

MODELS="${ORCA_MODELS_FILE:-$HOME/.orca/orca-models.json}"
STATE_DIR="${ORCA_QUOTA_STATE:-$HOME/.orca/quota}"

[[ -f "$MODELS" ]] || { echo "{\"error\":\"não achei $MODELS\"}"; exit 2; }
jq -e . "$MODELS" >/dev/null 2>&1 || { echo "{\"error\":\"$MODELS não é JSON válido\"}"; exit 2; }

cfg() { jq -r "$1" "$MODELS"; }
THRESHOLD="${ORCA_QUOTA_THRESHOLD:-$(cfg '.limites.pular_acima_de_pct // 95')}"
WARN_THRESHOLD="${ORCA_QUOTA_WARN:-$(cfg '.limites.avisar_acima_de_pct // 90')}"
DEVIN_DAILY_MAX="${ORCA_DEVIN_DAILY_MAX:-$(cfg '.limites.devin_usos_pagos_por_dia // 3')}"
PROFILE="${ORCA_PROFILE:-$(cfg '.perfil_ativo // "padrao"')}"

# ---------------------------------------------------------------------------
# LEITURA DE USO — cada função imprime um número 0-100 (o maior entre a
# janela de 5h e a semanal) ou nada se não souber.
# ---------------------------------------------------------------------------

usage_claude() {
  # Endpoint que o /status do Claude Code consulta. Não é API pública:
  # pode mudar. Se quebrar, o fallback reativo continua valendo.
  local cred="$HOME/.claude/.credentials.json" token
  [[ -f "$cred" ]] || return 0
  token=$(jq -r '.claudeAiOauth.accessToken // empty' "$cred" 2>/dev/null) || return 0
  [[ -n "$token" ]] || return 0
  curl -fsS --max-time 8 https://api.anthropic.com/api/oauth/usage \
    -H "Authorization: Bearer $token" \
    -H "anthropic-beta: oauth-2025-04-20" 2>/dev/null |
    jq -r '[.. | objects | .utilization? | numbers] | max // empty' 2>/dev/null
}

usage_codex() {
  # Precisa de uma ferramenta que leia o uso do Codex, por exemplo:
  #   uv tool install codex-cli-usage
  # Ajuste o jq ao JSON que ela imprimir.
  command -v codex-cli-usage >/dev/null || return 0
  codex-cli-usage json 2>/dev/null |
    jq -r '[.. | objects | (.used_percent? // .percent? // .utilization?) | numbers] | max // empty' 2>/dev/null
}

usage_agy() {
  # Antigravity: sem leitor confiável conhecido. Deixe vazio (desconhecido)
  # ou plugue aqui uma ferramenta que você confie.
  return 0
}

usage_devin() {
  # Devin cobra por uso; o controle aqui é o teto diário, não %.
  return 0
}

# ---------------------------------------------------------------------------

provider_pct() {
  local p="$1" forced="ORCA_QUOTA_FORCE_$1"
  if [[ -n "${!forced:-}" ]]; then echo "${!forced}"; return; fi
  "usage_$p" 2>/dev/null | head -n1
}

devin_count_today() {
  local f="$STATE_DIR/devin-$(date +%F)"
  [[ -f "$f" ]] && cat "$f" || echo 0
}

status_json() {
  local out="{}" p v
  for p in claude codex agy devin; do
    v=$(provider_pct "$p")
    if [[ "$v" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
      out=$(jq -c --arg p "$p" --argjson v "$v" '. + {($p): $v}' <<<"$out")
    else
      out=$(jq -c --arg p "$p" '. + {($p): null}' <<<"$out")
    fi
  done
  jq -c --argjson d "$(devin_count_today)" --argjson max "$DEVIN_DAILY_MAX" \
    --arg perfil "$PROFILE" --arg ts "$(date -Iseconds)" \
    '. + {devin_pagos_hoje: $d, devin_pagos_max: $max, perfil: $perfil, checked_at: $ts}' <<<"$out"
}

over() { [[ -n "$1" && "$1" != "null" ]] && awk -v a="$1" -v b="$2" 'BEGIN{exit !(a>=b)}'; }

pick() {
  local role="$1" routes st reasons=() warn=() entry p pct capped
  routes=$(jq -c --arg pf "$PROFILE" --arg r "$role" '.perfis[$pf][$r] // empty' "$MODELS")
  if [[ -z "$routes" ]]; then
    jq -nc --arg r "$role" --arg pf "$PROFILE" \
      --argjson have "$(jq -c --arg pf "$PROFILE" '.perfis[$pf] // {} | keys' "$MODELS")" \
      '{error:"papel \($r) não existe no perfil \($pf)", papeis:$have}'
    exit 2
  fi
  st=$(status_json)
  for p in claude codex agy; do
    pct=$(jq -r --arg p "$p" '.[$p] // empty' <<<"$st")
    over "$pct" "$WARN_THRESHOLD" && warn+=("$p")
  done
  local wjson; wjson=$(printf '%s\n' "${warn[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')

  while IFS= read -r entry; do
    p=$(jq -r .provider <<<"$entry"); capped=$(jq -r '.teto_diario // false' <<<"$entry")
    if [[ "$capped" == "true" ]] && (( $(devin_count_today) >= DEVIN_DAILY_MAX )); then
      reasons+=("$p/$(jq -r .model <<<"$entry"): teto diário ($DEVIN_DAILY_MAX) atingido"); continue
    fi
    pct=$(jq -r --arg p "$p" '.[$p] // empty' <<<"$st")
    if over "$pct" "$THRESHOLD"; then reasons+=("$p ${pct}% >= ${THRESHOLD}%"); continue; fi
    jq -c --arg r "$role" --arg pf "$PROFILE" --argjson w "$wjson" \
      --arg why "$(IFS='; '; echo "${reasons[*]:-primeira opção disponível}")" \
      '{papel:$r, perfil:$pf, provider, agent, model, teto_diario:(.teto_diario // false), reason:$why, warn:$w}' <<<"$entry"
    return 0
  done < <(jq -c '.[]' <<<"$routes")

  jq -nc --arg r "$role" --arg pf "$PROFILE" --arg why "$(IFS='; '; echo "${reasons[*]}")" \
    '{papel:$r, perfil:$pf, provider:null, reason:("nenhuma rota disponível: " + $why)}'
  return 1
}

profile_cmd() {
  if [[ -z "${1:-}" ]]; then
    jq -c '{perfil_ativo, disponiveis:(.perfis|keys)}' "$MODELS"; return
  fi
  jq -e --arg p "$1" '.perfis[$p]' "$MODELS" >/dev/null || { echo "{\"error\":\"perfil $1 não existe\"}"; exit 2; }
  local tmp; tmp=$(mktemp)
  jq --arg p "$1" '.perfil_ativo = $p' "$MODELS" >"$tmp" && cat "$tmp" >"$MODELS" && rm -f "$tmp"
  jq -c '{perfil_ativo}' "$MODELS"
}

mark() {
  [[ "${1:-}" == "devin" ]] || { echo "uso: mark devin" >&2; exit 2; }
  mkdir -p "$STATE_DIR"
  echo $(( $(devin_count_today) + 1 )) >"$STATE_DIR/devin-$(date +%F)"
  devin_count_today
}

case "${1:-}" in
  status) status_json ;;
  pick)   pick "${2:?papel: dev-front|dev-back|dev-back-2|senior|qa}" ;;
  perfil) profile_cmd "${2:-}" ;;
  mark)   mark "${2:-}" ;;
  *) sed -n '2,33p' "$0"; exit 2 ;;
esac
