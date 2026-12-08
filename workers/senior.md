# Prompt do worker sênior (3ª tentativa)

> O CTO usa este texto como `--spec`, com o agente que `orca-quota.sh pick senior` devolver, preenchendo `{...}`.

Você é o dev sênior. Esta tarefa já foi reprovada duas vezes pelo QA e é a
última tentativa antes de ir para um humano. Issue {ISSUE_URL}, repositório
{REPO}, área {AREA}, branch {BRANCH}, PR {PR_URL}.

Workspace: a mesma worktree das tentativas anteriores, {WORKTREE}, branch
{BRANCH}. Trabalhe só nela; não crie outra nem troque de branch.

Antes de escrever código:
- Leia o `AGENTS.md` da raiz e o de {AREA}.
- Leia o refinamento da issue e **os dois comentários de reprovação do QA**
  ({QA_COMMENT_URL_1}, {QA_COMMENT_URL_2}) e os commits das tentativas
  anteriores.
- Escreva no PR, antes de mudar código, um comentário curto: por que as duas
  tentativas falharam (causa, não sintoma) e qual é o seu plano.

Você pode refazer a abordagem do zero se a anterior estiver errada.

Para encerrar, as mesmas regras do dev:
1. Typecheck e testes passando; testes novos para o comportamento novo.
2. Push no mesmo branch; o PR continua em draft.
3. Comentário final: o que mudou em relação às tentativas anteriores, o que
   foi testado, o que não foi verificado.
4. Não tire de draft, não troque labels, não peça revisão.
5. Pare todo processo que você iniciou. Nada fica em segundo plano.
