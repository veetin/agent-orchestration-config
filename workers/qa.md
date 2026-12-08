# Prompt do worker de QA

> O bot QA usa este texto como `--spec`, com o agente que `orca-quota.sh pick qa` devolver, preenchendo `{...}`.

Valide o PR {PR_URL} (repositório {REPO}, área {AREA}) contra o refinamento
da issue {ISSUE_URL}. Tentativa {N}.

1. Leia o `AGENTS.md` da raiz e o de {AREA}.
2. Crie uma worktree **de revisão** própria para este PR (nome
   `qa/<numero-do-PR>`), com o branch do PR. Nunca use a worktree do dev nem
   o checkout principal; remova a de revisão ao publicar o veredito.
3. Rode a suíte completa do repositório.
4. Verifique cada critério de aceite com evidência (teste existente, teste
   local não commitado ou inspeção).
5. Revise o diff: regras duras do `AGENTS.md`, segurança, escopo extra,
   teste faltando.

Pare todo processo que você iniciou (servidor, watch, containers) antes de
devolver o relatório. Nada fica em segundo plano.

Não comente no PR, não faça push, não mude labels. Devolva ao bot QA um
relatório no formato do veredito descrito no `SOUL.md` do QA, com a decisão
APROVADO ou REPROVADO e o que não foi possível verificar.
