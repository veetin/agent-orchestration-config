# agent-orchestration-config

Configuration for an agent development flow running on Orca Bots (POC):
bot rules, worker prompts, models per role, queues, scripts and a
validation guide.

**Language convention:** rules, labels, scripts and docs are in English.
**Tasks and task conversations are in Brazilian Portuguese**: issue texts,
the issue template, the refinement section, comments written by bots and
humans, and PR bodies. Commit messages, branch names and PR titles follow
each repository's `AGENTS.md`.

## Install / update on the Orca computer

```
git clone https://github.com/veetin/agent-orchestration-config
cd agent-orchestration-config
./install.sh --dry-run   # check what it will copy
./install.sh             # copy into ~/.orca
```

To update later: `git pull && ./install.sh`. `install.sh` backs up each
bot's current `SOUL.md`, does not overwrite your `~/.orca/orca-models.json`
(use `--force-models` for that) and skips bots not yet created on the Orca
screen.

## What is here

```
install.sh              copies everything into ~/.orca (backup + keeps your models)
VALIDATION.md           step-by-step setup and validation guide
MODELS-AND-FALLBACK.md  how models are chosen and what happens when quota runs out
bots/
  refiner/SOUL.md       bot: refines the issue, asks what is missing, splits large tasks
  cto/SOUL.md           bot: dispatches, controls attempts, owns issue/PR state
  qa/SOUL.md            bot: validates PRs, only comments the verdict
workers/
  dev.md                dev prompt (front and back)
  senior.md             senior prompt (3rd attempt)
  qa.md                 QA worker prompt (up to 2 at once)
config/
  orca-models.json      worker models per role and profiles (goes to ~/.orca/)
github/
  ISSUE_TEMPLATE/orca.yml          template (Portuguese) that applies the label and calls the refiner
  workflows/orca-label-trigger.yml optional: `orca` label triggers the flow,
                                   merged sub-issue notifies the CTO on the epic
scripts/
  orca-labels.sh        create/remove the flow labels in a repo
  orca-quota.sh         provider usage and route choice with fallback
  orca-queue.sh         bot queues with a fixed order (refine, dev, qa)
  orca-reaper.sh        stops finished/idle workers (cron every 5 min)
```

## Decisions

- **Gate:** label **`orca`**. Statuses use the `orca:` prefix.
- **Bots:** refiner, CTO and QA. Devs and senior are CTO workers; QA scales
  with up to 2 workers of its own.
- **Approval** of the refined task is **human** (`orca:approved` + comment
  `@orca cto`).
- The **CTO** is the only one that changes labels and PR state. QA only
  comments. Nobody merges.
- **3 attempts:** dev → same dev → senior → `orca:needs-human`.
- **Large tasks:** the refiner proposes a split (`orca:awaiting-split`), you
  approve the plan once, it creates already-refined sub-issues (approved, or
  `orca:blocked` if they depend on another) and the original becomes
  `orca:epic`. A sub-issue only starts when its dependencies were merged. A
  part bigger than expected goes back to the refiner without using an
  attempt.
- **Isolated workspace:** every task runs in its own Orca worktree, created
  by the CTO from the main branch, named like the task branch. Attempts and
  fallback reuse it; QA validates in a separate review worktree; worktrees
  are removed after the merge.
- **No idle workers (RAM):** the worker stops the processes it started; the
  CTO and QA stop each worker as soon as it finishes, stop stuck ones (45 min
  without progress) and clean up on every trigger; `orca-reaper.sh` runs in
  cron every 5 min as a safety net, independent of the bots.
- **Queues with limits:** refiner 2 at a time, QA 2, devs 3 (+ 1 per area).
  The order is decided by `orca-queue.sh`, not by the bot: urgent
  (`orca:urgent` label) → class (refine: re-split > answered question; dev:
  attempt 2/3 > unblocked epic part; qa: retry) → priority
  (`orca:priority-high`/`-low`, or p0–p3 if the repo has them; no label =
  medium; field in the template) → time it entered the queue → repo served
  longest ago.
- **Models are not rules.** Bots: agent chosen on each bot's screen in Orca
  (initial suggestion: refiner and QA on Codex, CTO on Sonnet 5.5 with high
  effort). Workers: `~/.orca/orca-models.json` defines, per role, a list of
  options in order of preference, grouped in profiles (`default`, `economy`
  = everything on Devin SWE). Switch profile: `orca-quota.sh profile <name>`.
- **Quota fallback only for workers** (bots have a fixed agent): before each
  worker the CTO runs `orca-quota.sh pick <role>`; options whose provider is
  at 95%+ are skipped; `daily_cap` options respect the daily limit of paid
  Devin uses; a limit error mid-task reopens the same attempt with the next
  option. At 90%, the CTO warns on the issue to switch the bots' agent by
  hand. Full details: `MODELS-AND-FALLBACK.md`.
- **All conversation** happens in issues and PRs, in Portuguese.

## Flow

```
issue + label orca + "@orca refiner"
  → orca:refining ⇄ orca:needs-info            (or orca:queue-refine)
  → (large) orca:awaiting-split → you approve → sub-issues + orca:epic
  → orca:awaiting-approval
  → (you) orca:approved + "@orca cto"
  → orca:in-dev + orca:attempt-1 → draft PR     (or orca:queued)
  → orca:in-qa → QA verdict on the PR           (or orca:queue-qa)
      approved → orca:ready-to-merge (PR out of draft, your review requested)
      rejected → attempt-2 (same dev) → attempt-3 (senior) → orca:needs-human
```

## Setup order

See `VALIDATION.md`. In short:
1. Orca CLI + orchestration skills; confirm worktree/worker commands and
   model names.
2. Repos imported separately in Orca.
3. Labels (`scripts/orca-labels.sh owner/repo`) and the issue template in
   each POC repo.
4. Create the bots `refiner`, `cto`, `qa` on the Orca screen (paste each
   `SOUL.md`, Permissions → Ask for approval, Look around off, GitHub
   connector), then `./install.sh`.
5. Edit `~/.orca/orca-models.json` with the real agent/model names.
6. Reaper in cron. Optional: the GitHub Action.

## Not confirmed yet (the validation guide tests each)

- [ ] **Mention format.** Assumed `@orca refiner`, `@orca cto`, `@orca qa`.
- [ ] **Bot triggers bot?** If not: the CTO starts the QA worker itself and
      the QA bot stays for manual requests.
- [ ] **Agent/model ids** for `worker-start`.
- [ ] **Worker in a repo that is not open** in Orca.
- [ ] **PR ownership:** only one bot owns a PR at a time; confirm QA can
      comment and check out a CTO-owned PR.
- [ ] **Worktree and stop-worker commands** of the Orca CLI.
- [ ] **Usage reading** for Claude and Codex.
- [ ] **Ask for approval** may stall the flow at every command.

## End of the POC

`./scripts/orca-labels.sh owner/repo --remove` deletes the flow labels.
