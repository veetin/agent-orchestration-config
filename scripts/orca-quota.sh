#!/usr/bin/env bash
# orca-quota.sh — picks agent/model for each WORKER by role, with fallback.
#
# Models are NOT here: they live in ~/.orca/orca-models.json (profiles and
# roles). Edit that file to change models; this script only decides.
#
#   orca-quota.sh pick <role>          chosen route (JSON). Roles: those of the
#                                      active profile (default: dev-front,
#                                      dev-back, dev-back-2, senior, qa)
#   orca-quota.sh status               % used per provider (JSON)
#   orca-quota.sh profile              show the active and available profiles
#   orca-quota.sh profile <name>       switch the active profile (e.g. economy)
#   orca-quota.sh mark devin           record 1 PAID Devin use today
#
# pick output:
#   {"role":"dev-back","profile":"default","provider":"agy","agent":"agy",
#    "model":"claude-sonnet-5.5","model_flag":"--model claude-sonnet-5.5","daily_cap":false,
#    "reason":"claude 96% >= 95%","warn":["claude"]}
#
# model "config" (or "default") → model_flag is empty: launch without --model
# and the agent uses its own configured model (required for Devin).
#
# Rules:
#   - A provider with usage >= skip_above_pct is skipped.
#   - Unknown usage (null) counts as available (reactive fallback covers it).
#   - An entry with daily_cap=true is only used while today's paid Devin uses
#     are below devin_paid_uses_per_day. daily_cap=false is never skipped by
#     the cap.
#   - "warn" lists providers >= warn_above_pct.
#
# Test without spending: ORCA_QUOTA_FORCE_claude=99 orca-quota.sh pick dev-back
# Requires: bash, jq, curl.

set -uo pipefail

MODELS="${ORCA_MODELS_FILE:-$HOME/.orca/orca-models.json}"
STATE_DIR="${ORCA_QUOTA_STATE:-$HOME/.orca/quota}"

[[ -f "$MODELS" ]] || { echo "{\"error\":\"$MODELS not found\"}"; exit 2; }
jq -e . "$MODELS" >/dev/null 2>&1 || { echo "{\"error\":\"$MODELS is not valid JSON\"}"; exit 2; }

cfg() { jq -r "$1" "$MODELS"; }
THRESHOLD="${ORCA_QUOTA_THRESHOLD:-$(cfg '.limits.skip_above_pct // 95')}"
WARN_THRESHOLD="${ORCA_QUOTA_WARN:-$(cfg '.limits.warn_above_pct // 90')}"
DEVIN_DAILY_MAX="${ORCA_DEVIN_DAILY_MAX:-$(cfg '.limits.devin_paid_uses_per_day // 3')}"
PROFILE="${ORCA_PROFILE:-$(cfg '.active_profile // "default"')}"

# ---------------------------------------------------------------------------
# USAGE READERS — each prints a number 0-100 (the higher of the 5h and the
# weekly window) or nothing if unknown.
# ---------------------------------------------------------------------------

usage_claude() {
  # Endpoint queried by Claude Code's /status. Not a public API: it may
  # change. If it breaks, the reactive fallback still applies.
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
  # Needs a tool that reads Codex usage, for example:
  #   uv tool install codex-cli-usage
  # Adjust the jq to the JSON it prints.
  command -v codex-cli-usage >/dev/null || return 0
  codex-cli-usage json 2>/dev/null |
    jq -r '[.. | objects | (.used_percent? // .percent? // .utilization?) | numbers] | max // empty' 2>/dev/null
}

usage_agy() {
  # Antigravity: no known reliable reader. Leave empty (unknown) or plug in
  # a tool you trust here.
  return 0
}

usage_devin() {
  # Devin bills per use; control here is the daily cap, not a %.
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
    --arg profile "$PROFILE" --arg ts "$(date -Iseconds)" \
    '. + {devin_paid_today: $d, devin_paid_max: $max, profile: $profile, checked_at: $ts}' <<<"$out"
}

over() { [[ -n "$1" && "$1" != "null" ]] && awk -v a="$1" -v b="$2" 'BEGIN{exit !(a>=b)}'; }

pick() {
  local role="$1" routes st reasons=() warn=() entry p pct capped
  routes=$(jq -c --arg pf "$PROFILE" --arg r "$role" '.profiles[$pf][$r] // empty' "$MODELS")
  if [[ -z "$routes" ]]; then
    jq -nc --arg r "$role" --arg pf "$PROFILE" \
      --argjson have "$(jq -c --arg pf "$PROFILE" '.profiles[$pf] // {} | keys' "$MODELS")" \
      '{error:"role \($r) does not exist in profile \($pf)", roles:$have}'
    exit 2
  fi
  st=$(status_json)
  for p in claude codex agy; do
    pct=$(jq -r --arg p "$p" '.[$p] // empty' <<<"$st")
    over "$pct" "$WARN_THRESHOLD" && warn+=("$p")
  done
  local wjson; wjson=$(printf '%s\n' "${warn[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')

  while IFS= read -r entry; do
    p=$(jq -r .provider <<<"$entry"); capped=$(jq -r '.daily_cap // false' <<<"$entry")
    if [[ "$capped" == "true" ]] && (( $(devin_count_today) >= DEVIN_DAILY_MAX )); then
      reasons+=("$p/$(jq -r .model <<<"$entry"): daily cap ($DEVIN_DAILY_MAX) reached"); continue
    fi
    pct=$(jq -r --arg p "$p" '.[$p] // empty' <<<"$st")
    if over "$pct" "$THRESHOLD"; then reasons+=("$p ${pct}% >= ${THRESHOLD}%"); continue; fi
    jq -c --arg r "$role" --arg pf "$PROFILE" --argjson w "$wjson" \
      --arg why "$(IFS='; '; echo "${reasons[*]:-first option available}")" \
      '{role:$r, profile:$pf, provider, agent, model, model_flag:(if (.model // "config") == "config" or .model == "default" then "" else "--model " + .model end), daily_cap:(.daily_cap // false), reason:$why, warn:$w}' <<<"$entry"
    return 0
  done < <(jq -c '.[]' <<<"$routes")

  jq -nc --arg r "$role" --arg pf "$PROFILE" --arg why "$(IFS='; '; echo "${reasons[*]}")" \
    '{role:$r, profile:$pf, provider:null, reason:("no route available: " + $why)}'
  return 1
}

profile_cmd() {
  if [[ -z "${1:-}" ]]; then
    jq -c '{active_profile, available:(.profiles|keys)}' "$MODELS"; return
  fi
  jq -e --arg p "$1" '.profiles[$p]' "$MODELS" >/dev/null || { echo "{\"error\":\"profile $1 does not exist\"}"; exit 2; }
  local tmp; tmp=$(mktemp)
  jq --arg p "$1" '.active_profile = $p' "$MODELS" >"$tmp" && cat "$tmp" >"$MODELS" && rm -f "$tmp"
  jq -c '{active_profile}' "$MODELS"
}

mark() {
  [[ "${1:-}" == "devin" ]] || { echo "usage: mark devin" >&2; exit 2; }
  mkdir -p "$STATE_DIR"
  echo $(( $(devin_count_today) + 1 )) >"$STATE_DIR/devin-$(date +%F)"
  devin_count_today
}

case "${1:-}" in
  status)  status_json ;;
  pick)    pick "${2:?role: dev-front|dev-back|dev-back-2|senior|qa}" ;;
  profile) profile_cmd "${2:-}" ;;
  mark)    mark "${2:-}" ;;
  *) sed -n '2,30p' "$0"; exit 2 ;;
esac
