# AGENTS.md

> Template from `agent-orchestration-config`. Copy it to the repository root as `AGENTS.md`, fill in every `<...>`, delete sections that do not apply and remove this note. Agents (refiner, devs, QA, senior) read this file before working: keep it short, concrete and current.

## Overview

- **What it is:** <one or two sentences: what this service/app does and who uses it>.
- **Stack:** <language and version, framework, database, queue, infra>.
- **Main folders:**
  - `<src/>` — <what lives here>
  - `<tests/>` — <what lives here>
  - `<docs/>` — <what lives here>

### Subprojects (monorepo only)

| Area label | Path | What it is | Own AGENTS.md |
|---|---|---|---|
| `area:<name>` | `<apps/name>` | <description> | <yes/no> |

Each subproject with its own `AGENTS.md` adds to (never contradicts) this file.

## Commands

Run from the repository root unless noted. Agents must use exactly these.

```bash
# install dependencies
<command>

# run locally
<command>

# tests (full suite — QA runs this)
<command>

# tests for one area/file (devs run this while working)
<command>

# typecheck
<command>

# lint / format
<command>
```

## Environment

- Copy `<.env.example>` to `<.env>`; never commit `.env` or real credentials.
- Required variables: `<VAR_NAME>` — <what it is, example value>.
- Local services: <e.g. `docker compose up -d postgres redis`>.
- New Orca worktrees: <setup needed per worktree, e.g. `git submodule update --init --recursive`, dependency install; or "none">.

## Conventions

- **Branch:** `<type>/<issue>-<slug>` (e.g. `feat/42-date-filter`). Types: `feat`, `fix`, `chore`, `docs`, `refactor`, `test`.
- **Commit:** <e.g. Conventional Commits in English: `feat(scope): summary`>.
- **PR title:** <same format as the commit subject>.
- **PR body:** links the issue with `Closes #<n>`; says what changed, what was tested (commands and result) and what was not verified.
- **Code style:** <formatter/linter rules, naming conventions, file organization>.

## Language

- Code, identifiers, commit messages and PR titles: <English / Portuguese>.
- Issues, issue comments and PR bodies: Brazilian Portuguese.

## Hard rules

Breaking any of these is a reason for QA to reject the PR.

1. <e.g. Never store money as float; use integer cents / Decimal.>
2. <e.g. Never edit an applied migration; create a new one.>
3. <e.g. Never log secrets, tokens or personal data.>
4. <e.g. Every external call has a timeout and is idempotent on retry.>
5. Never commit secrets, `.env` files or credentials.
6. Do not change files outside the task's scope ("Fora de escopo" in the refinement).

## Tests

- New behavior needs a test in `<path pattern, e.g. tests/unit/**>`.
- Bug fixes need a test that fails without the fix.
- <Integration/E2E tests: when they are required and how to run them>.
- Tests must not depend on real external services; use <mocks/fixtures/containers>.

## Sensitive areas

Changes here need extra care and are flagged for human review in the PR body.

- `<path>` — <why it is sensitive, e.g. moves money / auth / migrations>.

## Definition of done

- [ ] Typecheck and tests pass (commands above).
- [ ] New or changed behavior has tests.
- [ ] Docs updated when behavior, setup or commands changed.
- [ ] No secrets, debug code or unrelated changes in the diff.
- [ ] Hard rules respected.
- [ ] PR body says what was tested and what was not verified.
- [ ] Every process started for the task (dev server, watchers, containers) is stopped.
