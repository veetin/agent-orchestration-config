#!/usr/bin/env bash
# Cria (ou atualiza) os labels do fluxo Orca num repositório.
#
# Uso:
#   ./orca-labels.sh owner/repo                      # só os labels do fluxo
#   ./orca-labels.sh owner/repo apps/console apps/api  # + labels area:<pasta> (monorepo)
#
# Precisa do gh autenticado com permissão de escrita no repo.
# Para remover tudo depois da POC: ./orca-labels.sh owner/repo --remove

set -euo pipefail

REPO="${1:?informe owner/repo}"
shift || true

LABELS=(
  "orca|5319e7|Gatilho: issue entra no fluxo dos agentes do Orca"
  "orca:refinando|c5def5|Refinador trabalhando"
  "orca:precisa-info|fbca04|Aguardando resposta humana na issue"
  "orca:aguardando-aprovacao|fbca04|Refinamento pronto, aguardando aprovação"
  "orca:aprovado|0e8a16|Aprovado por humano para desenvolvimento"
  "orca:aguardando-fila|d4c5f9|Aprovado, esperando dev livre ou área livre"
  "orca:em-dev|1d76db|Dev implementando"
  "orca:em-qa|1d76db|QA validando"
  "orca:pronto-pra-merge|0e8a16|QA aprovou, PR aguardando revisão humana"
  "orca:precisa-humano|b60205|Reprovado na 3a tentativa ou travado"
  "orca:tentativa-1|ededed|1a tentativa (dev)"
  "orca:tentativa-2|ededed|2a tentativa (mesmo dev)"
  "orca:tentativa-3|ededed|3a tentativa (sênior, Opus)"
  "orca:front|bfdadc|Tarefa de frontend"
  "orca:back|bfdadc|Tarefa de backend"
  "orca:complexa|e99695|Marcada pelo refinador como complexa"
  "orca:aguardando-divisao|fbca04|Tarefa grande: plano de divisão aguardando aprovação"
  "orca:epico|5319e7|Tarefa dividida em sub-issues; só acompanha as filhas"
  "orca:bloqueada|d4c5f9|Sub-issue esperando dependências serem mergeadas"
  "orca:fila-refino|d4c5f9|Na fila do refinador (limite de 2 ao mesmo tempo)"
  "orca:fila-qa|d4c5f9|PR na fila do QA (limite de 2 ao mesmo tempo)"
  "orca:urgente|b60205|Passa na frente em todas as filas"
  "orca:prioridade-alta|d93f0b|Prioridade alta nas filas"
  "orca:prioridade-baixa|c2e0c6|Prioridade baixa nas filas"
)

if [[ "${1:-}" == "--remove" ]]; then
  for entry in "${LABELS[@]}"; do
    name="${entry%%|*}"
    gh label delete "$name" -R "$REPO" --yes 2>/dev/null && echo "removido: $name" || true
  done
  exit 0
fi

for entry in "${LABELS[@]}"; do
  IFS="|" read -r name color desc <<<"$entry"
  gh label create "$name" -R "$REPO" --color "$color" --description "$desc" --force
  echo "ok: $name"
done

# Labels de área para monorepo (opcional)
for area in "$@"; do
  gh label create "area:$area" -R "$REPO" --color "c2e0c6" --description "Subprojeto $area" --force
  echo "ok: area:$area"
done
