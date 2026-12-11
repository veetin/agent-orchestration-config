# Validation guide: set up and validate the Orca Bots POC

Follow the phases in order. Only move on when the phase's checks give the
expected result. Record anything different in the "Findings" table at the
end.

Test repository: **awall-x402** (later, worker-bankben for the
"other repo" test).

Source of truth: this repository (`veetin/agent-orchestration-config`).
Wherever this guide says to copy files into `~/.orca/...`, run
`./install.sh` (after creating the bots on the Orca screen).

Language convention: rules, labels, scripts and docs are in English.
**Tasks and task conversations are in Portuguese**: issue texts, the
refinement, comments from the bots and the humans, PR bodies. Test issues
below are written in Portuguese on purpose.

---

## Phase 0 — Prerequisites (10 min)

- [ ] Orca up to date (Bots exist since 1.4.265). Settings → Bots enabled.
- [ ] In the Orca terminal, each agent opens and is logged in:
      `claude`, `codex`, `gemini` (or `agy`), `devin`.
- [ ] `gh auth status` shows your account with access to the POC repos.
- [ ] `jq` and `curl` installed (used by the scripts).
- [ ] (Optional) Codex usage reader: `uv tool install codex-cli-usage`.
- [ ] The computer stays on with Orca open during the tests.
- [ ] `git clone https://github.com/veetin/agent-orchestration-config`

**Check:** the four agents answer a "hi" in the Orca terminal.

---

## Phase 1 — CLI and orchestration (30 min)

1. Settings → General → **Command line**: turn on **orca-ide in other
   terminals** (Orca's own terminals already have it), and in **Orca skill
   for agents** click install for every agent you use (Devin included).
   The CLI command is `orca-ide` (not `orca`: on Ubuntu, `orca` is the GNOME
   screen reader).
2. Terminal:
   ```
   orca-ide skills install --skill orca-cli --skill orchestration
   orca-ide status --json
   orca-ide orchestration run-list --json
   ```
3. Agents, models and repos as Orca sees them:
   ```
   orca-ide agent installed --json        # valid --agent ids
   orca-ide agent models --help           # then list the model ids for each agent you use
   orca-ide repo list --json              # repo ids (the CTO uses --repo id:<id>)
   orca-ide repo add --path ~/workspace/<repo>   # register each repo of the flow if missing
   orca-ide skills get orchestration      # official worker guide
   ```
4. Test a real worker in its own new worktree. Run it **in a terminal opened
   inside Orca** (orchestration commands need the calling Orca terminal;
   a plain system terminal fails with `no_active_sender_terminal`). Devin
   rejects `--model`: it uses the model set in Devin itself (`/model`).
   ```
   orca-ide orchestration worker-start --environment local --spec "List the root files and finish." --worktree new-top-level --repo id:<repoId> --name orca-test-1 --agent devin --json
   orca-ide orchestration worker-list --environment local --json
   orca-ide worktree list --json
   ```
   Orca wakes the caller when the worker finishes; from a plain terminal,
   watch `worker-list` until it shows the worker settled.
5. Release/stop flags (used by the CTO, QA and the reaper):
   ```
   orca-ide orchestration worker-release --help
   orca-ide orchestration worker-stop --help
   ```
   Release the test worker, then remove the test worktree:
   `orca-ide worktree rm --worktree name:orca-test-1`.
6. Models: run `./install.sh` (or copy `config/orca-models.json` to
   `~/.orca/orca-models.json`) and replace `agent`/`model` with the real
   names, per role, the way you prefer.
7. Quota script:
   ```
   ~/.orca/bots/cto/scripts/orca-quota.sh status      # or ./scripts/orca-quota.sh
   ./scripts/orca-quota.sh profile
   ./scripts/orca-quota.sh pick dev-back
   ORCA_QUOTA_FORCE_claude=96 ./scripts/orca-quota.sh pick senior
   ./scripts/orca-quota.sh profile economy && ./scripts/orca-quota.sh pick dev-front
   ./scripts/orca-quota.sh profile default
   ```
8. Reaper (safety net against idle workers):
   ```
   ~/.orca/orca-reaper.sh --report     # RAM, workers, top memory processes
   ~/.orca/orca-reaper.sh              # simulation: shows what it would stop
   ```
   If the release/stop flags or JSON fields differ, adjust
   `ORCA_RELEASE_CMD`/`ORCA_STOP_CMD`/`ORCA_LIST_CMD` at the top of the script
   (or the jq).
   When the simulation is right, schedule it every 5 minutes:
   ```
   crontab -e
   */5 * * * * $HOME/.orca/orca-reaper.sh --apply >/dev/null 2>&1
   ```

**Check:**
- [ ] `status` and `run-list` return `"ok": true`.
- [ ] The test worktree was created by the CLI and shows up in Orca.
- [ ] The worker runs **inside it** (not in the main checkout), finishes,
      and `check` returns `worker_done`.
- [ ] Exact `worktree create` command and what to pass in `--worktree`
      written down; adjust the "Isolated workspace" section of the CTO
      `SOUL.md` if needed.
- [ ] Stopping the test worker removes it from `worker-list` and memory
      goes back down (`free -m` before and after).
- [ ] `worker-list` JSON format written down (id, status, time fields).
- [ ] Test worktree removed.
- [ ] `status` shows a number for `claude` (if `null`, the usage endpoint
      did not answer: preventive fallback does not work for Claude, only
      the reactive one — record in Findings).
- [ ] `codex` shows a number if you installed the reader; `agy` and `devin`
      stay `null` (expected).
- [ ] With `FORCE_claude=96`, `pick senior` skips Claude and returns the
      next option in your list.
- [ ] In the `economy` profile, every role returns Devin SWE.
- [ ] Reaper `--report` lists workers with real ids and statuses; the
      simulation only points at settled workers, never a running one;
      once scheduled, `~/.orca/reaper.log` gets a "done" line every 5 min.

> If orchestration fails here, stop: the design (CTO starting workers)
> depends on it. Alternative: every role becomes a bot (see Findings).

---

## Phase 2 — Repositories in Orca (10 min)

1. Add the parent folder of your clones to Orca and import the repos
   **separately** (not as a single project).
2. Monorepos: Settings → Repository → **Worktree Shared Paths** with `.env`
   and anything that should not be reinstalled per worktree.

**Check:**
- [ ] awall and worker-bankben show up as separate projects.
- [ ] Creating a worktree manually in awall works and already has
      `.env`/deps.

---

## Phase 3 — Labels and template in awall (10 min)

1. Labels:
   ```
   ./scripts/orca-labels.sh veetin/awall-x402
   ```
2. Template: copy `dist/github/ISSUE_TEMPLATE/orca.yml` (rendered by
   `install.sh` with your bot mentions; the `github/*.tmpl` files are only
   sources and cannot be used directly) to
   awall's `.github/ISSUE_TEMPLATE/orca.yml`. awall's `AGENTS.md` forbids committing
   to `master` directly: branch `chore/orca-issue-template`, PR, merge.
3. Queue: set `OWNERS` at the top of `scripts/orca-queue.sh` (installed
   copies too, or rerun `./install.sh`).

**Before applying to other repos:**
- If the organization (e.g. Clickpto) has default templates in a `.github`
  repository, they **disappear** from any repo that gets its own
  `.github/ISSUE_TEMPLATE` folder. Copy the org templates into the folder
  together with `orca.yml`.
- The labels script uses `--force`: an existing label with the same name
  (e.g. `area:console`) gets its color and description overwritten. Other
  labels in the repo are untouched.
- Old issues only enter the flow when they get the `orca` label. Send **a
  few at a time**: each one occupies the refiner (there is a queue, but do
  not overload it).

**Check:**
- [ ] `gh label list -R veetin/awall-x402 | grep orca` shows the 24 labels.
- [ ] "New issue" shows "Tarefa para os agentes (Orca)" with the
      Prioridade field, and the issue it creates already has the `orca`
      label.
- [ ] `./scripts/orca-queue.sh active refine` returns `0` and
      `./scripts/orca-queue.sh list refine` is empty.

---

## Phase 4 — Refiner bot (20 min)

1. Bots → **+** → New bot → Start from scratch.
   - Name: `refiner`. Agent: your choice (suggestion: Codex).
   - "Who it is and what it does": paste `bots/refiner/SOUL.md`.
   - Create. Then run `./install.sh` (copies the queue script).
2. Bot settings:
   - Permissions → **Ask for approval**.
   - Who can ask → only you.
   - **Look around** → off. Memory upkeep → weekly.
3. Connectors → **GitHub** → connect and allow awall.
4. Open the bot → Settings → Connectors → GitHub → **How to ask**. It shows
   the mention, e.g. `@orca-bots killua-refiner`. Put the prefix and the short
   name in `config/bots.env` (`ORCA_MENTION_PREFIX`, `BOT_REFINER`) and do
   the same for the CTO and QA bots when you create them. Rerun
   `./install.sh`: it fills the mentions into the `SOUL.md` files and renders
   the template and the Action into `dist/github/`.
5. On the same screen, check which **repositories** the GitHub connector
   covers. The test repository must be in the list; if not, add it to the
   connector (or use a repo that is already there as the test repo).

> Orca bots only react to mentions in **comments**, not in the issue body.
> After creating an issue, comment the refiner mention (or install the
> Action from phase 10, which comments it for you).

**Test R1 — vague task (question path):**
Create from the template: "Adicionar filtro por data na tabela de pagamentos
do console".
- [ ] The bot answers on the issue, in Portuguese (not only in the Orca
      chat).
- [ ] Label goes to `orca:refining`, then `orca:needs-info`, with numbered
      questions and suggested answers.
- [ ] You answer in a comment → it refines again.
- [ ] Ends with the `## Refinamento (orca)` section in the issue body,
      `area:`/`orca:front` applied and status `orca:awaiting-approval`.
- [ ] Approvals requested in Orca ("Needs you") make sense.

**Test R2 — gate:**
Create an issue **without** the template and without the `orca` label, only
with the mention.
- [ ] The bot comments once that the issue is not in the flow, and stops.

---

## Phase 5 — CTO bot and devs (30–40 min)

1. New bot: name `cto`, agent of your choice (suggestion: **Sonnet 5.5**,
   effort **High** — the control below the model list), paste
   `bots/cto/SOUL.md`.
2. Run `./install.sh` (copies `workers/dev.md`, `workers/senior.md`,
   `orca-quota.sh` and `orca-queue.sh` into the bot folder).
3. Same settings as the refiner (Ask for approval, only you, Look around
   off, GitHub connected).

**Test C1 — approval gate:**
On the R1 issue, before approving, comment `@orca-bots <cto>`.
- [ ] The CTO answers that the task was not approved, and stops.

**Test C2 — development:**
Apply `orca:approved` and comment `@orca-bots <cto>`.
- [ ] A new worktree named like the task branch shows up in Orca, and the
      CTO comments its name on the issue.
- [ ] Status `orca:in-dev` + `orca:attempt-1`, with a comment.
- [ ] The worker shows up in Orca with the agent returned by
      `pick dev-front`.
- [ ] The worker opens a **draft** PR, branch `<type>/<issue>-<slug>`,
      `Closes #n` in the body (in Portuguese), and reports
      typecheck/tests.
- [ ] As soon as the dev finishes, the CTO **stops the worker** (gone from
      `worker-list`) before moving on.
- [ ] The CTO switches to `orca:in-qa` and comments `@orca-bots <qa>` on the PR.
      (No QA bot yet: the comment stays unanswered. Expected.)

**Test C3 — another repo (after labels/template in bankben):**
A simple issue in worker-bankben, with awall open in Orca.
- [ ] The worker works in bankben, not awall. The task worktree must be
      created in bankben. If `worktree create` does not accept another
      repo, record it in Findings.

---

## Phase 6 — QA bot (20 min)

1. New bot: name `qa`, agent of your choice (suggestion: Codex), paste
   `bots/qa/SOUL.md`.
2. Run `./install.sh` (copies `workers/qa.md`, `orca-quota.sh` and
   `orca-queue.sh`).
3. Same settings as the others.

**Test Q1 — bot triggers bot:**
On the C2 PR, ask the CTO to resend to QA (or delete and redo the CTO's
`@orca-bots <qa>` comment).
- [ ] QA is triggered by the CTO's comment.
      **If not:** bots do not trigger bots. Plan B: in the CTO `SOUL.md`,
      replace flow step 4 with "start a QA worker with `workers/qa.md`" and
      have `install.sh` also copy that file into the CTO folder. The QA bot
      stays for manual requests.

**Test Q2 — verdict:**
- [ ] QA comment in the format with `<!-- orca-qa: ... -->`, tests run,
      criterion by criterion, in Portuguese, and `@orca-bots <cto>` at the end.
- [ ] QA did **not** touch labels or the draft state.
- [ ] If approved: the CTO takes the PR out of draft, requests your review,
      status `orca:ready-to-merge`, comments on the issue.

**Test Q3 — manual request:**
On any PR of yours (outside the flow), comment `@orca-bots <qa> revisa este PR`.
- [ ] It reviews and only comments.

---

## Phase 7 — Attempts and senior (30 min)

To force a rejection without waiting for a real error: add to the
refinement a criterion the dev will probably not meet on its own (e.g.
"o filtro deve ter teste E2E"), or ask QA on the PR: "@orca-bots <qa>, para testar
o fluxo, reprove esta tentativa pelo motivo X".

- [ ] Rejected on 1 → `orca:attempt-2`, **same dev role, same branch, same
      PR, same worktree**, and the dev reads QA's comment.
- [ ] QA validated in a separate `qa/<PR>` review worktree and removed it
      afterwards.
- [ ] Rejected on 2 → `orca:attempt-3`, **senior** role worker, which
      comments its diagnosis before touching code.
- [ ] Rejected on 3 → `orca:needs-human` with a summary of the three.
- [ ] Never two `orca:attempt-*` labels at the same time.

> To save the senior model's quota, you can stop at attempt 2 and validate
> attempt 3 only once.

---

## Phase 7a — Large task and split (40 min)

Create from the template in awall a clearly large task, for example:
"Tela de relatório de pagamentos no console: endpoint com filtro por data e
status, tabela no console com o filtro, export CSV e documentação".

1. Proposal:
   - [ ] The refiner sets `orca:awaiting-split` and comments the plan with
         parts, areas, dependencies and order (no cycles).
   - [ ] Ask for a change in the plan ("junte o CSV com o endpoint") and
         check that it comments the **whole** updated plan.
2. Approval: apply `orca:approved` and comment `@orca-bots <refiner>`.
   - [ ] Sub-issues created, each with its own refinement, `orca`,
         `area:*`, visible "Épico: #n" / "Depende de" lines and the hidden
         `orca-epic` / `orca-depends` markers.
   - [ ] Those without dependencies in `orca:approved`; those with
         dependencies in `orca:blocked`.
   - [ ] They show up as GitHub sub-issues (if linking fails, the checklist
         on the epic is enough — record in Findings).
   - [ ] The original becomes `orca:epic` with the `## Sub-tarefas (orca)`
         checklist.
3. Execution:
   - [ ] The CTO, triggered on the epic, starts only the sub-issues without
         dependencies, within the limit of 3 and the area rule.
   - [ ] The epic **never** becomes a worker.
4. Unblocking: merge the PR of a part that unblocks another.
   - [ ] With the Action installed: `@orca-bots <cto>` appears on the epic and the
         CTO moves the dependent from `orca:blocked` to `orca:approved` and
         starts it.
   - [ ] Without the Action: comment `@orca-bots <cto>` on the epic and check the
         same.
   - [ ] Epic checklist updated.
5. Re-split: on a sub-issue, have the worker report (or simulate) that it
   is too big.
   - [ ] The CTO stops the worker, goes back to `orca:refining`, calls the
         refiner, without increasing `orca:attempt-N`.
6. End: with all parts merged,
   - [ ] the CTO comments and closes the epic;
   - [ ] the worktrees of the merged sub-issues were removed.

---

## Phase 7b — Quota fallback (20 min)

Simulate an exhausted quota without spending anything. The bot may not
inherit your terminal's variables, so edit the **script copy in the CTO
folder** (`~/.orca/bots/cto/scripts/orca-quota.sh`) and add the line
`export ORCA_QUOTA_FORCE_claude=96` right below `set -uo pipefail`. Steps 2
and 3 add `ORCA_QUOTA_FORCE_agy=97` and `ORCA_DEVIN_DAILY_MAX=0` the same
way.

1. Approve a backend issue.
   - [ ] The CTO runs `pick`, starts the dev with the **next option** in the
         role's list instead of Claude, and comments the reason on the issue.
   - [ ] The 90% warning comment appears **once**, asking to switch the CTO
         bot's agent.
2. Also force agy (`export ORCA_QUOTA_FORCE_agy=97`).
   - [ ] The dev starts with the following option; if it has
         `daily_cap: true`, the CTO runs `mark devin`.
3. With the Devin cap at zero (`export ORCA_DEVIN_DAILY_MAX=0`):
   - [ ] Options with `daily_cap: true` are skipped; if the role's list ends
         with an uncapped one (e.g. Devin `swe-2`), it is used; otherwise the
         issue goes to `orca:queued` with the reason.
4. Profile switch: `orca-quota.sh profile economy` with tasks in the queue.
   - [ ] The next workers all start with the economy profile model, without
         touching any `SOUL.md`. Switch back with `profile default`.
5. Reactive fallback (if a real limit happens during the POC):
   - [ ] The CTO reopens the **same attempt** with another provider, without
         increasing `orca:attempt-N`.
6. Confirm that workers on agy and Devin read the repo's `AGENTS.md` (the PR
   follows the commit and branch conventions).

Delete those `export` lines from the script when done (or rerun
`./install.sh`).

---

## Phase 8 — Concurrency (20 min)

1. Create and approve **4 small issues** at once in awall, in different
   areas.
   - [ ] Every running task has its own worktree; no worker in the main
         checkout; no shared worktree.
   - [ ] At most 3 in `orca:in-dev`; the 4th in `orca:queued`, starting
         when one finishes.
   - [ ] Run `~/.orca/orca-reaper.sh --report` during and after: only
         working workers stay alive; at the end, none. Write down the free
         RAM at peak.
   - [ ] No dev server or container left over (`ps`, `docker ps`) after the
         tasks finish.
2. Create and approve **2 issues in the same area** (`area:console`).
   - [ ] Only one runs; the other waits in `orca:queued`.
3. Two PRs reaching QA together.
   - [ ] QA starts up to 2 workers and posts one verdict per PR.

---

## Phase 8b — Queues and order (30 min)

1. **Refiner limit:** apply the `orca` label (with `@orca-bots <refiner>`) to 4
   issues at once: two without priority, one with `orca:priority-high`, one
   with `orca:priority-low`.
   - [ ] Only 2 stay in `orca:refining`; the others go to
         `orca:queue-refine` with the "Na fila" comment (and the marker).
   - [ ] `./scripts/orca-queue.sh list refine` shows high before medium and
         low last.
   - [ ] When one finishes, the refiner picks the first in the queue on its
         own and comments "Saindo da fila".
2. **Urgent:** with a full queue, apply `orca:urgent` to a new issue.
   - [ ] It is the next one out, ahead of high.
3. **Reply:** answer an issue in `orca:needs-info` while the refiner is
   busy.
   - [ ] It enters with class `reply` and goes ahead of the normal ones.
4. **CTO queue:** with 3 devs busy, approve 2 normal tasks and force a QA
   rejection (attempt 2).
   - [ ] Attempt 2 leaves the queue before the normal ones.
   - [ ] A task whose area is busy is skipped, and the next one with a free
         area starts.
5. **QA queue:** 3 PRs reaching QA together.
   - [ ] 2 being validated, 1 with `orca:queue-qa`; after a verdict, QA
         picks the queued one.
6. **RAM:** run `~/.orca/orca-reaper.sh --report` with the refiner on 2
   refinements and write down the bot sessions' memory.
   - [ ] If there is headroom, the limit can go up to 3 (adjust the
         `SOUL.md`).

---

## Comparison: CTO on Sonnet vs Opus

After phases 5 to 8 with the CTO on Sonnet (High effort), switch the bot's
agent to **Opus 5.5** and run the **same 3 or 4 issues** again (duplicate
the issues to start fresh).

| Measure | Sonnet High | Opus 5.5 |
|---|---|---|
| Flow errors (wrong label, 2 statuses at once, worker in wrong repo/area, more than 3 devs) | | |
| Corrections you made by hand | | |
| Questions it sent to a human without need | | |
| Time from issue to PR ready to merge | | |
| Claude quota used (before and after, via `status`) | | |

Decision rule: if Sonnet makes a flow error more than once in 4 issues, or
often needs manual correction, use Opus. If they tie, keep Sonnet and save
Opus for the senior role.

---

## Phase 9 — Monorepo (15 min)

In one of your monorepos:
1. `./scripts/orca-labels.sh owner/repo apps/x apps/y` (the real folders).
2. Template copied; `AGENTS.md` at the root and in each subproject.

- [ ] The refiner applies the right `area:` or asks if unclear.
- [ ] The dev runs only the area's tests; QA runs the full suite.

---

## Phase 10 — (Optional) GitHub Action: label triggers, merge unblocks

1. Create a fine-grained PAT of yours with "Issues: Read and write" on the
   repo.
2. Repo secret `ORCA_TRIGGER_TOKEN`.
3. Copy `dist/github/workflows/orca-label-trigger.yml` (mentions already
   filled from `config/bots.env`) to `.github/workflows/`. Or copy
   `github/workflows/orca-label-trigger.yml` and set `REFINER_MENTION` /
   `CTO_MENTION` in its top `env` block by hand (the job fails with a clear
   error while they still say CHANGE-ME).

- [ ] On an old issue, adding the `orca` label posts `@orca-bots <refiner>` with
      your account, and the refiner starts.
- [ ] On an issue created from the template, the Action does not comment
      again.
- [ ] Labeling several old issues at once, from the 3rd on they go straight
      to `orca:queue-refine` without opening a refiner session.
- [ ] Applying `orca:approved` to a refined issue comments the CTO mention; on an issue in `orca:awaiting-split` it comments the refiner mention; on an epic sub-issue it does nothing.
- [ ] Answering an issue in `orca:needs-info` without a mention comments the refiner mention (or the CTO mention if the issue has an `orca:attempt-*` label); bot comments (with `<!-- orca-bot -->`) and comments that already mention a bot are ignored.
- [ ] Closing a sub-issue by merge comments `@orca-bots <cto>` on its epic.

---

## After validating

- [ ] Review what landed in "Needs you" and allow in Permissions what is
      safe (e.g. commenting and changing labels), keeping approval for pushes
      outside task branches, merges and anything outside the repo.
- [ ] Decide the CTO model from the Sonnet vs Opus comparison.
- [ ] Add the other repos (labels + template) gradually.
- [ ] End of the POC: `./scripts/orca-labels.sh owner/repo --remove`.

---

## Findings (fill in during the tests)

| Item | Expected | Actual result | Adjustment made |
|---|---|---|---|
| Mention format | `@orca-bots <short-name>` | confirmed (`@orca-bots killua-refiner`), **comments only** | `config/bots.env`; template no longer has a trigger field |
| Agent/model ids | codex, claude, gemini, devin | | |
| Bot triggers bot by comment | yes | | |
| Worker in a repo that is not open | yes | | |
| QA comments on a CTO-owned PR | yes | | |
| Parallel conversations on the same bot | yes | | |
| Does Ask for approval stall the flow? | — | | |
| `status` reads Claude usage | number | | |
| `status` reads Codex usage | number (with reader) | | |
| agy and Devin read `AGENTS.md` | yes | | |
| Bots can use Devin (SWE) as agent on the Orca screen | yes | | |
| Bots write in Portuguese on GitHub | yes | | |
| CTO Sonnet vs Opus | — | | |
| Sub-issue linking via API | works | | |
| `orca-ide worktree create` in any registered repo | yes | | |
| Stop-worker command | `worker-stop --id` | | |
| `worker-list` JSON fields | id, status, times | | |
| Free RAM at peak (3 devs + QA) | — | | |
| RAM per refiner session | — | | |
| `gh search` finds issues in all POC owners | yes | | |
| CTO triggered after merge (Action or manual) | yes | | |

## Changing models later

Details and scenarios: `MODELS-AND-FALLBACK.md`.

- **Workers:** edit `~/.orca/orca-models.json` (lists per role, in order of
  preference) or switch the whole profile with
  `orca-quota.sh profile <name>`. Create as many profiles as you like.
  Applies from the next worker on.
- **Bots:** each bot's agent is changed on its screen in Orca (Settings).
  E.g. tokens ran out → refiner, CTO and QA on Devin SWE on screen, and
  `orca-quota.sh profile economy` for the workers.
- No `SOUL.md` needs to change when models change.

## Common problems

| Symptom | Likely cause | What to do |
|---|---|---|
| Bot does not answer on the issue | Wrong mention format, repo not allowed in the connector, computer/Orca off | Check the connector; requests wait in the Orca Cloud queue for up to 1 day |
| Bot answers only in the Orca chat | `SOUL.md` not pasted in full | Re-run `./install.sh`; the "all conversation in the issue" rule is near the top |
| Bot writes in English on GitHub | Language rule ignored | Check the "Language" section of the `SOUL.md`; reinforce it |
| Flow stops without an error | Action waiting in "Needs you" | Approve on the bot's Home |
| Worker in the wrong repo or in the main checkout | Worker started without the task worktree | Check that the CTO created the worktree and passed it in `--worktree` |
| RAM growing / computer freezing | Workers or processes (dev server, containers) not stopped | `orca-reaper.sh --report` to see; `--apply` to stop; check `ps`/`docker ps`; reinforce the rule in the `SOUL.md` |
| Worktrees piling up | Cleanup did not run after the merge | Remove those of closed issues by hand and reinforce step 7 in the CTO `SOUL.md` |
| Two status labels at once | Bot did not remove the previous one | Fix by hand and reinforce the rule in the `SOUL.md` |
