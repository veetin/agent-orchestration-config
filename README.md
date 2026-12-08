# agent-orchestration-config

Configuração do fluxo de agentes com Bots do Orca (POC): regras dos bots,
prompts dos workers, modelos por papel, filas, scripts e roteiro de validação.

## Instalar / atualizar no computador do Orca

```
git clone https://github.com/veetin/agent-orchestration-config
cd agent-orchestration-config
./install.sh --dry-run   # confere o que vai copiar
./install.sh             # copia para ~/.orca
```

Para atualizar depois: `git pull && ./install.sh`. O `install.sh` faz backup
do `SOUL.md` atual de cada bot, não sobrescreve o seu `~/.orca/orca-models.json`
(use `--force-models` para isso) e pula bots que ainda não foram criados na
tela do Orca. Nas instruções abaixo e no `ROTEIRO.md`, onde estiver "copie
para `~/.orca/...`", basta rodar o `install.sh`.

---

# POC: fluxo de agentes com Bots do Orca

## O que tem aqui

> Modelos e fallback por cota: veja **`MODELOS-E-FALLBACK.md`**.

```
install.sh              copia tudo para ~/.orca (backup + não apaga seus modelos)
MODELOS-E-FALLBACK.md   como escolher modelos e o que acontece quando a cota acaba
bots/
  refinador/SOUL.md   bot           refina a issue, pergunta o que faltar
  cto/SOUL.md         bot           distribui, controla tentativas, dono do estado
  qa/SOUL.md          bot           valida PRs, só comenta o veredito
workers/
  dev.md              prompt dos devs (front e back)
  senior.md           prompt do sênior (3a tentativa)
  qa.md               prompt dos workers de QA (até 2 simultâneos)
config/
  orca-models.json    modelos dos workers por papel e perfis (vai para ~/.orca/)
github/
  ISSUE_TEMPLATE/orca.yml          template que já aplica o label e chama o refinador
  workflows/orca-label-trigger.yml opcional: label `orca` dispara o fluxo e
                                   merge de sub-issue avisa o CTO no épico
scripts/
  orca-labels.sh      cria/remove os labels do fluxo num repo
  orca-quota.sh       uso das assinaturas e escolha de rota com fallback
  orca-reaper.sh      para workers terminados/ociosos (cron a cada 5 min)
  orca-queue.sh       filas dos bots com ordem fixa (refino, dev, qa)
```

## Decisões

- Gatilho: label **`orca`**. Status com prefixo `orca:`.
- **Modelos não são regra.** Bots: agente escolhido na tela de cada bot no
  Orca (sugestão inicial: refinador e QA em Codex, CTO em Sonnet 5.5 com
  esforço alto). Workers: `~/.orca/orca-models.json` define, por papel
  (dev-front, dev-back, dev-back-2, senior, qa), uma lista de opções em
  ordem de preferência, organizada em perfis (`padrao`, `economia` = tudo em
  Devin SWE). Trocar perfil: `orca-quota.sh perfil <nome>`. Os `SOUL.md` só
  falam de papéis.
- Fallback de cota **só nos workers** (bots têm agente fixo): antes de cada
  worker o CTO roda `orca-quota.sh pick <papel>`; opção com 95%+ é pulada;
  opções marcadas `teto_diario` respeitam o limite diário de usos pagos do
  Devin; erro de limite no meio reabre a mesma tentativa na próxima opção.
  Aos 90%, o CTO avisa na issue para trocar o agente dos bots manualmente.
- 3 tentativas: dev → mesmo dev → sênior → `orca:precisa-humano`.
- Workspace isolado: toda tarefa roda numa worktree própria do Orca, criada
  pelo CTO a partir da branch principal, com o nome do branch da tarefa.
  Tentativas e fallback reutilizam a mesma; o QA valida numa worktree de
  revisão separada; worktrees são removidas depois do merge.
- Filas com limite: refinador 2 por vez, QA 2, devs 3 (+ 1 por área). Ordem
  decidida pelo `orca-queue.sh`, não pelo bot: urgente (label
  `orca:urgente`) → classe (refino: nova divisão > retorno de pergunta;
  dev: tentativa 2/3 > parte de épico desbloqueada; qa: tentativa) →
  prioridade (`orca:prioridade-alta`/`-baixa`, ou p0–p3 se o repo tiver;
  sem label = média; campo no template) → ordem de entrada na fila →
  repo atendido há mais tempo.
- Workers não ficam ociosos (RAM): o worker para os processos que abriu; o CTO
  e o QA param cada worker assim que ele termina, param travados (45 min sem
  progresso) e fazem faxina a cada acionamento; o `orca-reaper.sh` roda no
  cron a cada 5 min como rede de segurança, independente dos bots.
- Tarefa grande: o refinador propõe a divisão (`orca:aguardando-divisao`),
  você aprova o plano uma vez, ele cria sub-issues já refinadas (aprovadas ou
  `orca:bloqueada` se dependem de outra) e a original vira `orca:epico`. Uma
  sub-issue só começa quando as dependências foram mergeadas. Parte maior que
  o previsto volta ao refinador sem gastar tentativa.
- Máx. 3 devs simultâneos; nunca dois na mesma área.
- Toda conversa em issues e PRs.

## Fluxo

```
issue + label orca + "@orca refinador"
  → orca:refinando ⇄ orca:precisa-info
  → (grande) orca:aguardando-divisao → você aprova → sub-issues + orca:epico
  → orca:aguardando-aprovacao
  → (você) orca:aprovado + "@orca cto"
  → orca:em-dev + orca:tentativa-1  → PR draft
  → orca:em-qa  → veredito do QA no PR
      aprovado  → orca:pronto-pra-merge (PR sai de draft, revisão pedida a você)
      reprovado → tentativa-2 (mesmo dev) → tentativa-3 (sênior) → orca:precisa-humano
```

## Configuração, na ordem

1. **CLI e skills do Orca:** Settings → General → Orca CLI; depois
   `orca skills install --skill orca-cli --skill orchestration` e confira
   `orca status --json` e `orca orchestration run-list --json` (`"ok": true`).
2. **Repositórios:** adicione a pasta-mãe dos clones ao Orca, importando cada
   repo separado. Nos monorepos, configure Worktree Shared Paths
   (Settings → Repository) para `.env`/dependências.
3. **Labels** em cada repo da POC: `./scripts/orca-labels.sh owner/repo`
   (monorepo: `./scripts/orca-labels.sh owner/repo apps/console apps/api`).
4. **Template:** copie `github/ISSUE_TEMPLATE/orca.yml` para
   `.github/ISSUE_TEMPLATE/` de cada repo.
5. **Bots** (Bots → + → Start from scratch), um de cada:
   - nome curto `refinador`, agente à sua escolha, cole o `SOUL.md`;
   - nome curto `cto`, agente à sua escolha, cole o `SOUL.md`;
     copie `workers/dev.md` e `workers/senior.md` para
     `~/.orca/bots/cto/workers/` e `scripts/orca-quota.sh` para
     `~/.orca/bots/cto/scripts/`;
   - nome curto `qa`, agente à sua escolha, cole o `SOUL.md`; copie `workers/qa.md`
     para `~/.orca/bots/qa/workers/` e `scripts/orca-quota.sh` para
     `~/.orca/bots/qa/scripts/`.
   Em cada um: Permissions → **Ask for approval** (no primeiro teste),
   **Look around** desligado, Connectors → GitHub.
6. **(Opcional) Action:** copie `github/workflows/orca-label-trigger.yml` para
   `.github/workflows/` e crie o secret `ORCA_TRIGGER_TOKEN`.

## Confirmar no primeiro teste (não verificado)

- [ ] **Formato da menção.** Usei `@orca refinador`, `@orca cto`, `@orca qa`.
      Confira em Connectors → GitHub como o Orca espera a menção e ajuste nos
      três `SOUL.md`, no template e na Action.
- [ ] **Bot aciona bot?** O CTO chama o QA e o QA chama o CTO por menção em
      comentário. Se o comentário de um bot não acionar o outro: o CTO passa a
      abrir o worker de QA ele mesmo (`workers/qa.md`) e o bot QA fica só para
      pedidos manuais.
- [ ] **Ids de agente e modelo no `worker-start`** (`--agent`): confira em
      `orca skills get orchestration` os nomes reais e coloque-os em
      `~/.orca/orca-models.json`.
- [ ] **Worker em outro repo:** o CTO consegue abrir worker no repo da issue
      sem ele estar aberto? Teste com uma issue no awall e outra no
      worker-bankben.
- [ ] **Dono do PR:** só um bot é dono de um PR por vez. Confirme que o QA
      consegue comentar e fazer checkout num PR do CTO.
- [ ] **Ask for approval** pode travar o fluxo a cada comando. Depois de ver
      o fluxo funcionando, decida o que liberar.

## Primeiro teste sugerido

Uma issue simples no awall pelo template. Só o refinador → você aprova → CTO
com 1 dev → QA. Só depois ligue os 3 devs e os 2 workers de QA.

## Fim da POC

`./scripts/orca-labels.sh owner/repo --remove` apaga os labels do fluxo.
