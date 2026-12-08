# Modelos e fallback por cota

Como os agentes escolhem modelo e o que acontece quando os tokens de uma
assinatura acabam. **Nenhum modelo é regra**: tudo aqui é configuração sua.

---

## 1. Dois tipos de agente, duas formas de configurar

| | Bots (refinador, CTO, QA) | Workers (devs, sênior, workers de QA) |
|---|---|---|
| Onde se escolhe o modelo | Tela do bot no Orca (Settings → Agent) | `~/.orca/orca-models.json` |
| Troca automática quando a cota acaba | **Não** (agente fixo no Orca) | **Sim** (fallback por lista) |
| Como trocar manualmente | Mudar o agente na tela do bot | Editar o arquivo ou trocar o perfil |
| Vale a partir de | Próxima conversa do bot | Próximo worker aberto |

Os `SOUL.md` falam só de **papéis**, nunca de modelos. Trocar modelo nunca
exige mudar regra.

---

## 2. O arquivo de modelos dos workers

Local: `~/.orca/orca-models.json` (um só, usado pelos três bots). Modelo de
partida no pacote: `config/orca-models.json`.

```json
{
  "perfil_ativo": "padrao",
  "limites": {
    "pular_acima_de_pct": 95,
    "avisar_acima_de_pct": 90,
    "devin_usos_pagos_por_dia": 3
  },
  "perfis": {
    "padrao": {
      "dev-back": [
        { "provider": "claude", "agent": "claude", "model": "claude-sonnet-5.5" },
        { "provider": "agy",    "agent": "agy",    "model": "claude-sonnet-5.5" },
        { "provider": "devin",  "agent": "devin",  "model": "sonnet", "teto_diario": true },
        { "provider": "devin",  "agent": "devin",  "model": "swe",    "teto_diario": false }
      ]
    },
    "economia": {
      "dev-back": [ { "provider": "devin", "agent": "devin", "model": "swe", "teto_diario": false } ]
    }
  }
}
```

- **Papéis:** `dev-front`, `dev-back`, `dev-back-2` (segundo dev de back em
  paralelo), `senior` (3ª tentativa), `qa` (workers do QA).
- **Lista em ordem de preferência:** a primeira opção disponível é usada.
- **`provider`:** de qual cota a opção consome (`claude`, `codex`, `agy`,
  `devin`). É por ele que o limite é verificado. O mesmo modelo pode
  aparecer por provedores diferentes (ex.: Sonnet pelo Claude, pelo agy e
  pelo Devin).
- **`agent` / `model`:** os nomes que o Orca usa para abrir o worker
  (confira na Fase 1 do roteiro).
- **`teto_diario`:** `true` = opção paga do Devin, conta no limite diário;
  `false` = sem teto (ex.: Devin SWE). Coloque uma opção sem teto no fim
  das listas para o trabalho nunca parar.
- **Perfis:** conjuntos completos de listas. Crie quantos quiser.

---

## 3. Regras de fallback dos workers

Aplicadas pelo `orca-quota.sh pick <papel>`, que o CTO e o QA rodam
**antes de abrir cada worker**.

### 3.1 Preventivo (antes de começar)
1. O script lê o uso atual de cada provedor (janela de 5h e semanal; vale a
   maior).
2. Percorre a lista do papel no perfil ativo:
   - provedor com uso **≥ 95%** → pula;
   - opção com `teto_diario: true` e Devin já com **3 usos pagos hoje** →
     pula;
   - uso **desconhecido** → **não** pula (conta como disponível).
3. Usa a primeira opção que sobrar.
4. Nenhuma sobrou → a tarefa vai para `orca:aguardando-fila` com o motivo.

### 3.2 Reativo (estourou no meio)
Se um worker parar com erro de limite (rate limit, quota, 429, "usage
limit"):
1. O CTO para esse worker.
2. Roda `pick` de novo e reabre **a mesma tentativa**, na **mesma
   worktree e branch**, com a próxima opção.
3. **Não conta** como nova tentativa (`orca:tentativa-N` não sobe).

### 3.3 Registro
Toda vez que uma opção é pulada, o CTO comenta na issue, por exemplo:
"dev-back rodando em agy/claude-sonnet-5.5: claude 96% ≥ 95%".
Usos pagos do Devin são contados com `orca-quota.sh mark devin`.

---

## 4. Bots: aviso e troca manual

- O agente do bot não muda sozinho. Se o provedor dele acabar, o bot para.
- Quando o `pick` detecta Claude ou Codex **≥ 90%**, o CTO comenta **uma
  vez por dia** na issue: "⚠️ <provedor> passou de 90%. Considere trocar o
  agente do bot <nome> em Settings até o reset."
- Para trocar: tela do bot no Orca → Agent → escolha outro. Volte quando a
  cota resetar.
- Sugestão para reduzir o risco: deixar os bots em provedores diferentes
  (ex.: refinador e QA em Codex, CTO em Sonnet) e nenhum bot no mesmo
  provedor que mais trabalha nos workers.

---

## 5. Cenários prontos

| Situação | O que fazer |
|---|---|
| Dia normal | Perfil `padrao`. Nada a fazer: o fallback cuida dos picos. |
| Claude perto do fim da semana | Nada nos workers (pulam o Claude sozinhos). Se o CTO usa Claude, troque o agente dele na tela ao receber o aviso de 90%. |
| Todos os tokens acabaram | `orca-quota.sh perfil economia` (workers em Devin SWE) e, na tela de cada bot, agente Devin SWE. |
| Cota resetou | `orca-quota.sh perfil padrao` e devolva os agentes dos bots. |
| Quero um modelo diferente num papel | Edite a lista do papel no `orca-models.json`. |
| Quero parar de gastar Devin pago | `devin_usos_pagos_por_dia: 0` (opções sem teto continuam valendo). |

---

## 6. Comandos

```
orca-quota.sh perfil              # perfil ativo e disponíveis
orca-quota.sh perfil economia     # troca o perfil
orca-quota.sh status              # % usado por provedor, usos pagos do Devin hoje
orca-quota.sh pick dev-back       # qual opção seria usada agora, e por quê
ORCA_QUOTA_FORCE_claude=96 orca-quota.sh pick senior   # simula Claude no limite
```

---

## 7. Limitações conhecidas

- **Leitura de uso:**
  - Claude: lê pelo endpoint que o `/status` do Claude Code usa (não é API
    pública; pode mudar).
  - Codex: só com um leitor instalado (ex.: `codex-cli-usage`); pode
    precisar ajuste.
  - agy e Devin: **não lidos** (ficam "desconhecido"). Para eles vale só o
    fallback reativo (3.2) e o teto diário do Devin.
- **Mesmo modelo, comportamento diferente:** Sonnet pelo Claude Code, pelo
  agy e pelo Devin usam ferramentas diferentes. Confirme na Fase 7b que
  todos leem o `AGENTS.md` do repositório.
- **Cota do Claude no agy** é separada e costuma ser apertada: trate como
  reserva.
- Os nomes `agent`/`model` do arquivo de exemplo são suposições até a Fase 1
  do roteiro.
