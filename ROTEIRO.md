# Roteiro: configurar e validar a POC dos Bots do Orca

Siga as fases na ordem. Só passe para a próxima quando o teste da fase der o
resultado esperado. Anote o que for diferente na tabela "Descobertas" no fim.

Repositório de teste: **awall-x402** (depois, worker-bankben para o teste de
outro repo).

Arquivos usados: este repositório (`veetin/agent-orchestration-config`).
Onde o roteiro diz para copiar arquivos para `~/.orca/...`, rode
`./install.sh` (depois de criar os bots na tela do Orca).

---

## Fase 0 — Pré-requisitos (10 min)

- [ ] Orca atualizado (Bots existem desde a 1.4.265). Settings → Bots ligado.
- [ ] No terminal do Orca, cada agente abre e está logado:
      `claude`, `codex`, `gemini` (ou `agy`), `devin`.
- [ ] `gh auth status` mostra sua conta com acesso aos repos da POC.
- [ ] `jq` e `curl` instalados (usados pelo script de cota).
- [ ] (Opcional) leitor de uso do Codex: `uv tool install codex-cli-usage`.
- [ ] O PC fica ligado e com o Orca aberto durante os testes.

**Valida:** os quatro agentes respondem um "oi" no terminal do Orca.

---

## Fase 1 — CLI e orquestração (15 min)

1. Settings → General → **Orca CLI** → registrar.
2. Terminal:
   ```
   orca skills install --skill orca-cli --skill orchestration
   orca status --json
   orca orchestration run-list --json
   ```
3. Descubra os nomes dos agentes e como escolher modelo:
   ```
   orca skills get orchestration
   ```
   Anote os ids de agente e os nomes de modelo de tudo que você quer usar
   (Claude, Codex, Gemini/agy, Devin e seus modelos, inclusive o SWE).
4. Teste um worker de verdade, dentro do awall:
   ```
   orca skills get orca-cli        # veja como criar worktree pela CLI
   orca worktree create ...         # crie uma worktree de teste no awall, ex. chore/0-orca-teste
   orca orchestration worker-start --spec "Liste os arquivos da raiz e termine." --worktree <a-worktree-criada> --agent codex --json
   orca orchestration check --wait --types worker_done,escalation,question --timeout-ms 300000 --json
   orca orchestration worker-list --json
   ```

**Valida:**
- [ ] `status` e `run-list` retornam `"ok": true`.
- [ ] A worktree de teste foi criada pela CLI e aparece no Orca.
- [ ] O worker roda **dentro dela** (não no checkout principal), termina e o
      `check` devolve `worker_done`.
- [ ] Anote o comando exato de `worktree create` e o que passar em
      `--worktree`, e ajuste a seção "Workspace isolado" do `SOUL.md` do CTO.
- [ ] Descubra o comando de **parar** um worker (`orca skills get
      orchestration`) e teste num worker de teste: ele some do
      `worker-list` e a memória volta (veja com `free -m` antes e depois).
- [ ] Anote o comando e o formato do JSON do `worker-list` (nomes dos campos
      de id, status e horário).
- [ ] Remova a worktree de teste.

6. **Reaper** (rede de segurança contra worker ocioso):
   ```
   cp scripts/orca-reaper.sh ~/.orca/orca-reaper.sh
   ~/.orca/orca-reaper.sh --report     # RAM, workers e processos que mais gastam
   ~/.orca/orca-reaper.sh              # simulação: mostra o que pararia
   ```
   Se o comando de parar ou os campos forem diferentes, ajuste
   `ORCA_STOP_CMD`/`ORCA_LIST_CMD` no topo do script (ou o jq).
   Quando a simulação estiver certa, agende a cada 5 minutos:
   ```
   crontab -e
   */5 * * * * $HOME/.orca/orca-reaper.sh --apply >/dev/null 2>&1
   ```
   - [ ] `--report` lista os workers com id e status reais.
   - [ ] A simulação aponta só workers terminados/ociosos, nunca um ativo.
   - [ ] Depois de agendado, `~/.orca/reaper.log` ganha uma linha "fim" a
         cada 5 min.
- [ ] Ids de agente/modelo anotados. Copie `config/orca-models.json` para
      `~/.orca/orca-models.json` e troque os `agent`/`model` pelos nomes
      reais, do jeito que você preferir por papel.

5. Script de cota:
   ```
   ./scripts/orca-quota.sh status
   ./scripts/orca-quota.sh perfil
   ./scripts/orca-quota.sh pick dev-back
   ORCA_QUOTA_FORCE_claude=96 ./scripts/orca-quota.sh pick senior
   ./scripts/orca-quota.sh perfil economia && ./scripts/orca-quota.sh pick dev-front
   ./scripts/orca-quota.sh perfil padrao
   ```

**Valida também:**
- [ ] `status` mostra um número para `claude` (se vier `null`, o endpoint de
      uso não respondeu: o fallback preventivo não funciona para o Claude,
      só o reativo — anote em Descobertas).
- [ ] `codex` com número se instalou o leitor; `agy` e `devin` ficam `null`
      (esperado).
- [ ] Com `FORCE_claude=96`, o `pick senior` pula o Claude e devolve a
      próxima opção da sua lista.
- [ ] No perfil `economia`, todo papel devolve Devin SWE.

> Se a orquestração falhar aqui, pare: o desenho (CTO abrindo workers)
> depende dela. Alternativa: cada papel vira bot (ver Descobertas).

---

## Fase 2 — Repositórios no Orca (10 min)

1. Adicione a pasta-mãe dos clones ao Orca e importe os repos **separados**
   (não como um projeto só).
2. Nos monorepos: Settings → Repository → **Worktree Shared Paths** com
   `.env` e o que mais não deve ser reinstalado por worktree.

**Valida:**
- [ ] awall e worker-bankben aparecem como projetos distintos.
- [ ] Criar uma worktree manual no awall funciona e já tem `.env`/deps.

---

## Fase 3 — Labels e template no awall (10 min)

1. Labels:
   ```
   ./scripts/orca-labels.sh veetin/awall-x402
   ```
2. Template: copie `github/ISSUE_TEMPLATE/orca.yml` para
   `.github/ISSUE_TEMPLATE/orca.yml` do awall. Pelo `AGENTS.md` do awall,
   nada direto em `master`: branch `chore/orca-issue-template`, PR, merge.

**Antes de aplicar em outros repos:**
- Se a organização (ex.: Clickpto) tem templates padrão num repositório
  `.github`, eles **somem** do repo que ganhar a pasta
  `.github/ISSUE_TEMPLATE`. Copie os templates da org para a pasta junto com
  o `orca.yml`.
- O script de labels usa `--force`: label já existente com o mesmo nome
  (ex.: `area:console`) tem cor e descrição sobrescritas. Os outros labels do
  repo não mudam.
- Issues antigas só entram no fluxo quando recebem o label `orca`. Mande
  **poucas por vez**: cada uma ocupa o refinador (há fila, mas não abuse).

**Valida:**
- [ ] `gh label list -R veetin/awall-x402 | grep orca` mostra os 24 labels.
- [ ] Em "New issue" aparece "Tarefa para os agentes (Orca)", com o campo
      Prioridade, e a issue criada por ele já vem com o label `orca`.
- [ ] Fila: ajuste `OWNERS` no topo de `scripts/orca-queue.sh` e rode
      `./scripts/orca-queue.sh active refino` (deve dar `0`) e
      `./scripts/orca-queue.sh list refino` (vazio).

---

## Fase 4 — Bot refinador (20 min)

1. Bots → **+** → New bot → Start from scratch.
   - Nome curto: `refinador`. Agente: o que preferir (sugestão: Codex).
   - Copie `scripts/orca-queue.sh` para `~/.orca/bots/refinador/scripts/`.
   - "Who it is and what it does": cole `bots/refinador/SOUL.md`.
   - Create.
2. Settings do bot:
   - Permissions → **Ask for approval**.
   - Who can ask → só você.
   - **Look around** → desligado. Memory upkeep → semanal.
3. Connectors → **GitHub** → conectar e liberar o awall.
4. Veja na tela do conector **como o bot deve ser mencionado** no GitHub.
   Se não for `@orca refinador`, troque em: template, os 3 `SOUL.md` e a
   Action.

**Teste R1 — tarefa vaga (caminho com pergunta):**
Crie pelo template: "Adicionar filtro por data na tabela de pagamentos do
console".
- [ ] Bot responde na issue (não só no chat do Orca).
- [ ] Label vai para `orca:refinando` e depois `orca:precisa-info`, com
      perguntas numeradas e sugestão de resposta.
- [ ] Você responde no comentário → ele volta a refinar.
- [ ] Termina com a seção `## Refinamento (orca)` no corpo da issue,
      `area:`/`orca:front` aplicados e status `orca:aguardando-aprovacao`.
- [ ] Aprovações pedidas no Orca ("Needs you") fazem sentido.

**Teste R2 — portão:**
Crie uma issue **sem** o template e sem o label `orca`, só com a menção.
- [ ] Bot comenta uma vez que a issue não está no fluxo e para.

---

## Fase 5 — Bot CTO e devs (30–40 min)

1. Novo bot: nome curto `cto`, agente à sua escolha (sugestão: **Sonnet 5.5**, esforço **High**, o
   controle abaixo da lista de modelos), cole `bots/cto/SOUL.md`.
2. Copie para a pasta do bot:
   `~/.orca/bots/cto/workers/dev.md`, `~/.orca/bots/cto/workers/senior.md`
   e, em `~/.orca/bots/cto/scripts/`, `orca-quota.sh` (rotas ajustadas) e
   `orca-queue.sh` (OWNERS ajustado).
3. Mesmas settings do refinador (Ask for approval, só você, Look around
   desligado, GitHub conectado).

**Teste C1 — portão de aprovação:**
Na issue do R1, antes de aprovar, comente `@orca cto`.
- [ ] CTO responde que a tarefa não foi aprovada e para.

**Teste C2 — desenvolvimento:**
Aplique `orca:aprovado` e comente `@orca cto`.
- [ ] Uma worktree nova, com o nome do branch da tarefa, aparece no Orca,
      e o CTO comenta o nome dela na issue.
- [ ] Status `orca:em-dev` + `orca:tentativa-1`, com comentário.
- [ ] Worker aparece no Orca com o agente que o `pick dev-front` devolveu.
- [ ] Worker abre PR **em draft**, branch `<tipo>/<issue>-<slug>`,
      `Closes #n` no corpo, e relata typecheck/testes.
- [ ] Assim que o dev termina, o CTO **para o worker** (some do
      `worker-list`) antes de seguir.
- [ ] CTO muda para `orca:em-qa` e comenta `@orca qa` no PR.
      (Ainda não há bot QA: o comentário fica sem resposta. Normal.)

**Teste C3 — outro repo (depois de configurar labels/template no bankben):**
Uma issue simples no worker-bankben, com o awall aberto no Orca.
- [ ] O worker trabalha no bankben, não no awall.
      A worktree da tarefa tem que ser criada no bankben. Se o
      `worktree create` não aceitar outro repo, anote em Descobertas.

---

## Fase 6 — Bot QA (20 min)

1. Novo bot: nome curto `qa`, agente à sua escolha (sugestão: Codex), cole `bots/qa/SOUL.md`.
2. Copie `workers/qa.md` para `~/.orca/bots/qa/workers/qa.md`, e
   `scripts/orca-quota.sh` e `scripts/orca-queue.sh` para
   `~/.orca/bots/qa/scripts/`.
3. Mesmas settings dos outros.

**Teste Q1 — bot aciona bot:**
No PR do C2, peça ao CTO para reenviar ao QA (ou apague e refaça o
comentário `@orca qa` do CTO).
- [ ] O QA é acionado pelo comentário do CTO.
      **Se não for:** bot não aciona bot. Plano B: no `SOUL.md` do CTO, troque
      o passo 4 por "abra um worker de QA com `workers/qa.md`" e copie esse
      arquivo também para a pasta do CTO. O bot QA fica para pedidos manuais.

**Teste Q2 — veredito:**
- [ ] Comentário do QA no formato com `<!-- orca-qa: ... -->`, testes
      rodados, critério por critério, e `@orca cto` no final.
- [ ] QA **não** mexeu em labels nem no draft.
- [ ] Se aprovado: CTO tira o PR de draft, pede sua revisão, status
      `orca:pronto-pra-merge`, comenta na issue.

**Teste Q3 — pedido manual:**
Num PR qualquer seu (fora do fluxo), comente `@orca qa revisa este PR`.
- [ ] Ele revisa e só comenta.

---

## Fase 7 — Tentativas e sênior (30 min)

Para forçar reprovação sem esperar um erro real: na issue, acrescente ao
refinamento um critério que o dev provavelmente não vai cumprir sozinho
(ex.: "o filtro deve ter teste E2E") ou peça ao QA no PR: "@orca qa, para
testar o fluxo, reprove esta tentativa pelo motivo X".

- [ ] Reprovado na 1 → `orca:tentativa-2`, **mesmo dev, mesmo branch,
      mesmo PR, mesma worktree**, e o dev lê o comentário do QA.
- [ ] O QA validou numa worktree de revisão `qa/<PR>` separada e a removeu
      depois.
- [ ] Reprovado na 2 → `orca:tentativa-3`, worker do papel **senior**, que
      comenta o diagnóstico antes de mexer no código.
- [ ] Reprovado na 3 → `orca:precisa-humano` com resumo das três.
- [ ] Nunca dois labels `orca:tentativa-*` ao mesmo tempo.

> Para poupar cota do modelo do sênior, pode parar na tentativa 2 e validar a 3 uma única vez.

---

## Fase 7a — Tarefa grande e divisão (40 min)

Crie pelo template no awall uma tarefa claramente grande, por exemplo:
"Tela de relatório de pagamentos no console: endpoint com filtro por data e
status, tabela no console com o filtro, export CSV e documentação".

1. Proposta:
   - [ ] Refinador marca `orca:aguardando-divisao` e comenta o plano com
         partes, áreas, dependências e ordem (sem ciclo).
   - [ ] Peça uma mudança no plano ("junte o CSV com o endpoint") e confira
         que ele recomenta o plano **inteiro** atualizado.
2. Aprovação: aplique `orca:aprovado` e comente `@orca refinador`.
   - [ ] Sub-issues criadas, cada uma com refinamento próprio, `orca`,
         `area:*`, "Épico: #n" e "Depende de".
   - [ ] As sem dependência em `orca:aprovado`; as com dependência em
         `orca:bloqueada`.
   - [ ] Aparecem como sub-issues no GitHub (se o vínculo falhar, o checklist
         no épico basta — anote em Descobertas).
   - [ ] Original vira `orca:epico` com o checklist `## Sub-tarefas (orca)`.
3. Execução:
   - [ ] O CTO, acionado no épico, inicia só as sub-issues sem dependência,
         dentro do limite de 3 e da regra de área.
   - [ ] O épico **nunca** vira worker.
4. Desbloqueio: faça o merge do PR de uma parte que destrava outra.
   - [ ] Com a Action instalada: aparece `@orca cto` no épico e o CTO troca a
         dependente de `orca:bloqueada` para `orca:aprovado` e inicia.
   - [ ] Sem a Action: comente `@orca cto` no épico e confira o mesmo.
   - [ ] Checklist do épico atualizado.
5. Re-divisão: numa sub-issue, peça ao worker (ou simule) que ela é grande
   demais.
   - [ ] CTO para o worker, volta para `orca:refinando`, chama o refinador,
         sem subir `orca:tentativa-N`.
6. Final: com todas as partes mergeadas,
   - [ ] o CTO comenta e fecha o épico.
   - [ ] As worktrees das sub-issues mergeadas foram removidas.

---

## Fase 7b — Fallback de cota (20 min)

Simule cota estourada sem gastar nada. O bot pode não herdar variáveis do
seu terminal, então edite a **cópia do script na pasta do CTO**
(`~/.orca/bots/cto/scripts/orca-quota.sh`) e acrescente logo abaixo de
`set -uo pipefail` a linha `export ORCA_QUOTA_FORCE_claude=96`. Os passos
2 e 3 acrescentam `ORCA_QUOTA_FORCE_agy=97` e `ORCA_DEVIN_DAILY_MAX=0` do
mesmo jeito.

1. Aprove uma issue de backend.
   - [ ] O CTO roda o `pick`, abre o dev na **próxima opção** da lista do
         papel em vez do Claude, e comenta na issue o motivo.
   - [ ] O comentário de aviso de 90% sai **uma vez**, pedindo para trocar o
         agente do bot CTO.
2. Force também o agy (`export ORCA_QUOTA_FORCE_agy=97`).
   - [ ] O dev abre na opção seguinte; se ela tiver `teto_diario: true`, o
         CTO roda `mark devin`.
3. Com o teto do Devin zerado (`export ORCA_DEVIN_DAILY_MAX=0`):
   - [ ] Opções com `teto_diario: true` são puladas; se a lista do papel
         terminar numa sem teto (ex.: Devin SWE), ela é usada; se não, a
         issue vai para `orca:aguardando-fila` com o motivo.
4. Troca de perfil: `orca-quota.sh perfil economia` com tarefas na fila.
   - [ ] Os próximos workers abrem todos no modelo do perfil economia, sem
         mexer em nenhum `SOUL.md`. Volte com `perfil padrao`.
5. Fallback reativo (se acontecer um limite de verdade durante a POC):
   - [ ] O CTO reabre a **mesma tentativa** em outro provedor, sem subir o
         `orca:tentativa-N`.
6. Confirme que o worker no agy e no Devin leu o `AGENTS.md` do repo (o PR
   segue o padrão de commit e branch).

Apague essas linhas `export` do script ao terminar.

---

## Fase 8 — Concorrência (20 min)

1. Crie e aprove **4 issues pequenas** de uma vez no awall, em áreas
   diferentes.
   - [ ] Cada tarefa em execução tem a sua worktree; nenhum worker no
         checkout principal; nenhuma worktree compartilhada.
   - [ ] Rode `~/.orca/orca-reaper.sh --report` durante e depois: só ficam
         vivos workers trabalhando; ao final, nenhum. Anote a RAM livre no
         pico.
   - [ ] Nenhum servidor de dev ou container sobrando (`ps`, `docker ps`)
         depois que as tarefas terminam.
   - [ ] No máximo 3 em `orca:em-dev`; a 4ª em `orca:aguardando-fila` e
         começa quando uma terminar.
2. Crie e aprove **2 issues na mesma área** (`area:console`).
   - [ ] Só uma roda; a outra espera em `orca:aguardando-fila`.
3. Dois PRs chegando ao QA juntos.
   - [ ] QA abre até 2 workers e publica um veredito por PR.

---

## Comparação: CTO em Sonnet x Opus

Depois das Fases 5 a 8 com o CTO em Sonnet (esforço High), troque o agente
do bot para **Opus 5.5** e rode as **mesmas 3 ou 4 issues** de novo
(duplique as issues para começar do zero).

| Medida | Sonnet High | Opus 5.5 |
|---|---|---|
| Erros de fluxo (label errado, 2 status juntos, worker no repo/área errada, passou de 3 devs) | | |
| Correções que você fez à mão | | |
| Perguntas que ele mandou para humano sem precisar | | |
| Tempo da issue até o PR pronto pra merge | | |
| Cota do Claude gasta (antes e depois, pelo `status`) | | |

Regra de decisão: se o Sonnet errar o fluxo mais de 1 vez em 4 issues, ou
exigir correção manual com frequência, use Opus. Se empatar, fique no Sonnet
e guarde o Opus para o sênior.

---

## Fase 8b — Filas e ordem (30 min)

1. **Limite do refinador:** aplique o label `orca` (com `@orca refinador`)
   em 4 issues de uma vez: duas sem prioridade, uma com
   `orca:prioridade-alta`, uma com `orca:prioridade-baixa`.
   - [ ] Só 2 ficam em `orca:refinando`; as outras vão para
         `orca:fila-refino` com o comentário "Na fila" (e o marcador).
   - [ ] `./scripts/orca-queue.sh list refino` mostra a alta antes da média
         e a baixa por último.
   - [ ] Ao terminar uma, o refinador pega sozinho a primeira da fila e
         comenta "Saindo da fila".
2. **Urgente:** com fila cheia, aplique `orca:urgente` numa issue nova.
   - [ ] Ela é a próxima a sair, à frente da alta.
3. **Retorno:** responda uma issue em `orca:precisa-info` com o refinador
   ocupado.
   - [ ] Ela entra com classe `retorno` e passa à frente das normais.
4. **Fila do CTO:** com 3 devs ocupados, aprove 2 tarefas normais e force
   uma reprovação no QA (tentativa 2).
   - [ ] A tentativa 2 sai da fila antes das normais.
   - [ ] Uma tarefa cuja área está ocupada é pulada, e a próxima com área
         livre começa.
5. **Fila do QA:** 3 PRs chegando ao QA juntos.
   - [ ] 2 em validação, 1 com `orca:fila-qa`; ao publicar um veredito, o
         QA pega o da fila.
6. **RAM:** rode `~/.orca/orca-reaper.sh --report` com o refinador em 2
   refinamentos e anote a memória das sessões do bot.
   - [ ] Se sobrar folga, dá para subir o limite para 3 (ajuste no `SOUL.md`).

---

## Fase 9 — Monorepo (15 min)

Num monorepo seu:
1. `./scripts/orca-labels.sh owner/repo apps/x apps/y` (as pastas reais).
2. Template copiado; `AGENTS.md` na raiz e em cada subprojeto.

- [ ] Refinador aplica o `area:` certo ou pergunta se não estiver claro.
- [ ] Dev roda só os testes da área; QA roda a suíte completa.

---

## Fase 10 — (Opcional) GitHub Action: label dispara e merge destrava

1. Crie um fine-grained PAT seu com "Issues: Read and write" no repo.
2. Secret `ORCA_TRIGGER_TOKEN` no repo.
3. Copie `github/workflows/orca-label-trigger.yml` para `.github/workflows/`.

- [ ] Numa issue antiga, adicionar o label `orca` gera o comentário
      `@orca refinador` com a sua conta, e o refinador começa.
- [ ] Numa issue criada pelo template, a Action não comenta de novo.
- [ ] Rotulando várias issues antigas de uma vez, a partir da 3ª elas entram
      direto em `orca:fila-refino`, sem abrir sessão do refinador.
- [ ] Fechar uma sub-issue por merge comenta `@orca cto` no épico dela.

---

## Depois de validar

- [ ] Revisar o que ficou em "Needs you" e liberar em Permissions o que é
      seguro (ex.: comentar e trocar labels), mantendo aprovação para push
      fora de branch de tarefa, merge e qualquer coisa fora do repo.
- [ ] Decidir o modelo do CTO pela tabela da comparação Sonnet x Opus.
- [ ] Adicionar os outros repos (labels + template) aos poucos.
- [ ] Fim da POC: `./scripts/orca-labels.sh owner/repo --remove`.

---

## Descobertas (preencha durante os testes)

| Item | Esperado | Resultado real | Ajuste feito |
|---|---|---|---|
| Formato da menção | `@orca <nome>` | | |
| Ids de agente/modelo | codex, claude, gemini, devin | | |
| Bot aciona bot por comentário | sim | | |
| Worker em repo não aberto | sim | | |
| QA comenta em PR do CTO | sim | | |
| Conversas paralelas no mesmo bot | sim | | |
| Ask for approval trava o fluxo? | — | | |
| `status` lê o uso do Claude | número | | |
| `status` lê o uso do Codex | número (com leitor) | | |
| agy e Devin leem o `AGENTS.md` | sim | | |
| Bots podem usar Devin (SWE) como agente na tela do Orca | sim | | |
| CTO Sonnet x Opus | — | | |
| Vínculo de sub-issue via API | funciona | | |
| `orca worktree create` em qualquer repo registrado | sim | | |
| Comando de parar worker | `worker-stop --id` | | |
| Campos do JSON do `worker-list` | id, status, horários | | |
| RAM livre no pico (3 devs + QA) | — | | |
| RAM por sessão do refinador | — | | |
| `gh search` acha issues em todas as orgs da POC | sim | | |
| CTO é acionado após merge (Action ou manual) | sim | | |

## Trocar modelos depois

Detalhes e cenários: `MODELOS-E-FALLBACK.md`.

- **Workers:** edite `~/.orca/orca-models.json` (listas por papel, em ordem
  de preferência) ou troque o perfil inteiro com
  `orca-quota.sh perfil <nome>`. Crie quantos perfis quiser (ex.: um perfil
  "fim-de-mes" só com o que ainda tem cota). Vale a partir do próximo worker.
- **Bots:** o agente de cada bot é trocado na tela do bot no Orca (Settings).
  Ex.: tokens acabaram → refinador, CTO e QA em Devin SWE na tela, e
  `orca-quota.sh perfil economia` para os workers.
- Nenhum `SOUL.md` precisa mudar quando os modelos mudam.

## Problemas comuns

| Sintoma | Provável causa | O que fazer |
|---|---|---|
| Bot não responde na issue | Menção no formato errado, repo não liberado no conector, PC/Orca desligado | Conferir conector; pedidos ficam na fila do Orca Cloud por até 1 dia |
| Bot responde só no chat do Orca | `SOUL.md` não foi colado inteiro | Recolar; a regra "toda conversa na issue" está no topo |
| Fluxo para sem erro | Ação esperando em "Needs you" | Aprovar na Home do bot |
| Worker no repo errado ou no checkout principal | Worker aberto sem a worktree da tarefa | Conferir se o CTO criou a worktree e passou ela em `--worktree` |
| RAM subindo / computador travando | Workers ou processos (dev server, containers) não foram parados | `orca-reaper.sh --report` para ver; `--apply` para parar; conferir `ps`/`docker ps`; reforçar a regra no `SOUL.md` |
| Worktrees acumulando | Limpeza não rodou após o merge | Remover à mão as de issues fechadas e reforçar o passo 7 no `SOUL.md` do CTO |
| Dois labels de status juntos | Bot não removeu o anterior | Corrigir à mão e reforçar a regra no `SOUL.md` |
