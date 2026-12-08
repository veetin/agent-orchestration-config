#!/usr/bin/env bash
# orca-queue.sh — filas dos bots (refinador, devs do CTO, QA) com ordem fixa.
#
# Os bots NÃO decidem a ordem: chamam este script.
#
#   orca-queue.sh active refino           nº de issues em orca:refinando (todas as orgs)
#   orca-queue.sh marker <classe>         texto do comentário de entrada na fila
#   orca-queue.sh list <fila>             fila ordenada (JSON, uma linha por item)
#   orca-queue.sh next <fila>             primeiro da fila (JSON) ou vazio
#   orca-queue.sh served <fila> <owner/repo>   registra que o repo foi atendido
#
# Filas e labels:
#   refino → issues com  orca:fila-refino
#   dev    → issues com  orca:aguardando-fila   (fila do CTO)
#   qa     → PRs    com  orca:fila-qa
#
# Ordem (do mais importante ao menos):
#   1. classe   (label orca:urgente sempre vira "urgente")
#        refino: urgente > redividir > retorno > normal
#        dev:    urgente > tentativa > desbloqueada > normal
#        qa:     urgente > tentativa > normal
#   2. prioridade: orca:prioridade-alta (ou p0*/p1*) > média (sem label, p2*)
#                  > orca:prioridade-baixa (ou p3*)
#   3. hora de entrada na fila (do comentário marcador; a mais antiga primeiro)
#   4. repo atendido há mais tempo (desempate)
#   Com ORCA_QUEUE_FAIR=1, o item 4 passa à frente do 3 (reveza entre repos).
#
# Config:
#   ORCA_OWNERS="veetin Clickpto"   donos (usuário/org) onde procurar
#   ORCA_QUEUE_STATE=~/.orca/queue  onde guarda "último atendido" por repo
# Requer: gh autenticado, jq.

set -uo pipefail

# AJUSTE: donos (usuário/org) dos repos da POC, separados por espaço
OWNERS="${ORCA_OWNERS:-veetin Clickpto}"
STATE="${ORCA_QUEUE_STATE:-$HOME/.orca/queue}"
FAIR="${ORCA_QUEUE_FAIR:-0}"
GH="${ORCA_GH:-gh}"

die() { echo "$*" >&2; exit 2; }
[[ -n "$OWNERS" ]] || die "defina ORCA_OWNERS (ex.: export ORCA_OWNERS=\"veetin Clickpto\")"

label_of() {
  case "$1" in
    refino) echo "orca:fila-refino" ;;
    dev)    echo "orca:aguardando-fila" ;;
    qa)     echo "orca:fila-qa" ;;
    *) die "fila desconhecida: $1 (refino|dev|qa)" ;;
  esac
}
kind_of() { [[ "$1" == "qa" ]] && echo prs || echo issues; }

class_rank() { # class_rank <fila> <classe>
  case "$1:$2" in
    *:urgente) echo 0 ;;
    refino:redividir|dev:tentativa|qa:tentativa) echo 1 ;;
    refino:retorno|dev:desbloqueada) echo 2 ;;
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

marker_of() { # marker_of <owner/repo> <number> → "classe entrou" do último marcador
  $GH api "repos/$1/issues/$2/comments?per_page=100" 2>/dev/null |
    jq -r '[.[] | .body | capture("<!-- orca-fila: classe=(?<c>[a-z]+) entrou=(?<t>[0-9TZ:+-]+) -->")]
           | last | if . then "\(.c) \(.t)" else empty end' 2>/dev/null
}

last_served() { # epoch do último atendimento do repo nesta fila (0 se nunca)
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
    jq -e 'index("orca:urgente")' <<<"$labels" >/dev/null && cls="urgente"
    prio=$(jq -r 'if any(.[]; .=="orca:prioridade-alta" or test("^p[01]([^0-9]|$)")) then 0
                  elif any(.[]; .=="orca:prioridade-baixa" or test("^p3([^0-9]|$)")) then 2
                  else 1 end' <<<"$labels")
    jq -nc --arg repo "$repo" --argjson n "$num" --arg url "$(jq -r .url <<<"$it")" \
      --arg title "$(jq -r .title <<<"$it")" --arg cls "$cls" \
      --argjson cr "$(class_rank "$q" "$cls")" --argjson pr "$prio" \
      --arg entered "$entered" --argjson ee "$(to_epoch "$entered")" \
      --argjson ls "$(last_served "$q" "$repo")" \
      '{repo:$repo, number:$n, url:$url, title:$title, classe:$cls, prioridade:(["alta","média","baixa"][$pr]),
        entrou:$entered, _k:[$cr,$pr,$ee,$ls]}'
  done | jq -sc --argjson fair "$FAIR" '
      sort_by(if $fair == 1 then [._k[0], ._k[1], ._k[3], ._k[2]] else ._k end)
      | to_entries | map(.value + {posicao: (.key + 1)} | del(._k)) | .[]'
}

case "${1:-}" in
  active)
    [[ "${2:-}" == "refino" ]] || die "uso: active refino"
    search issues "orca:refinando" | jq 'length' ;;
  marker)
    c="${2:?classe}"; echo "<!-- orca-fila: classe=$c entrou=$(date -u +%Y-%m-%dT%H:%M:%SZ) -->" ;;
  list) list_queue "${2:?fila: refino|dev|qa}" ;;
  next) list_queue "${2:?fila: refino|dev|qa}" | head -n1 ;;
  served)
    q="${2:?fila}"; r="${3:?owner/repo}"; label_of "$q" >/dev/null
    mkdir -p "$STATE/$q"; date +%s >"$STATE/$q/$(echo "$r" | tr '/' '_')"; echo ok ;;
  *) sed -n '2,32p' "$0"; exit 2 ;;
esac
