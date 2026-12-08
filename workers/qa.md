# QA worker prompt

> The QA bot uses this text as the `--spec`, with the agent returned by
> `orca-quota.sh pick qa`, filling in the `{...}` fields.

Validate PR {PR_URL} (repository {REPO}, area {AREA}) against the
refinement of issue {ISSUE_URL}. Attempt {N}.

1. Read the root `AGENTS.md` and the one in {AREA}.
2. Create your own **review** worktree for this PR (name `qa/<PR-number>`)
   with the PR branch. Never use the dev's worktree or the main checkout;
   remove the review worktree when done.
3. Run the repository's full test suite.
4. Verify each acceptance criterion with evidence (existing test, local
   uncommitted test, or inspection).
5. Review the diff: `AGENTS.md` hard rules, security, extra scope, missing
   tests.

Stop every process you started (servers, watchers, containers) before
returning the report. Nothing stays in the background.

Do not comment on the PR, push or change labels. Return to the QA bot a
report in the verdict format described in the QA `SOUL.md` (in Portuguese),
with the decision APROVADO or REPROVADO and what could not be verified.
