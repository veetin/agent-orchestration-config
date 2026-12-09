# Models and quota fallback

How the agents choose a model and what happens when a subscription runs out
of tokens. **No model is a rule**: everything here is your configuration.

---

## 1. Two kinds of agent, two ways to configure

| | Bots (refiner, CTO, QA) | Workers (devs, senior, QA workers) |
|---|---|---|
| Where the model is chosen | The bot's screen in Orca (Settings → Agent) | `~/.orca/orca-models.json` |
| Switches automatically when quota runs out | **No** (fixed agent in Orca) | **Yes** (list-based fallback) |
| How to switch manually | Change the agent on the bot's screen | Edit the file or switch the profile |
| Applies from | The bot's next conversation | The next worker started |

The `SOUL.md` files only talk about **roles**, never models. Changing a model
never requires changing a rule.

---

## 2. The worker models file

Location: `~/.orca/orca-models.json` (a single file, used by the three bots;
`install.sh` creates it from `config/orca-models.json` if missing and never
overwrites yours unless you pass `--force-models`).

```json
{
  "active_profile": "default",
  "limits": {
    "skip_above_pct": 95,
    "warn_above_pct": 90,
    "devin_paid_uses_per_day": 3
  },
  "profiles": {
    "default": {
      "dev-back": [
        { "provider": "claude", "agent": "claude", "model": "claude-sonnet-5.5" },
        { "provider": "agy",    "agent": "agy",    "model": "claude-sonnet-5.5" },
        { "provider": "devin",  "agent": "devin",  "model": "config",    "daily_cap": false }
      ]
    },
    "economy": {
      "dev-back": [ { "provider": "devin", "agent": "devin", "model": "config", "daily_cap": false } ]
    }
  }
}
```

- **Roles:** `dev-front`, `dev-back`, `dev-back-2` (second backend dev in
  parallel), `senior` (3rd attempt), `qa` (QA workers).
- **List in order of preference:** the first available option is used.
- **`provider`:** which subscription the option consumes (`claude`,
  `codex`, `agy`, `devin`). The limit is checked per provider. The same model
  can appear through different providers (e.g. Sonnet through Claude, agy
  and Devin).
- **Devin:** Orca cannot choose Devin's model at launch (`--model` is rejected).
  Use `"model": "config"`; every Devin worker runs the model set in Devin
  itself (open `devin`, `/model`, e.g. SWE-2). Changing it there changes all
  Devin workers.
- **`agent` / `model`:** `agent` is an id from `orca-ide agent installed --json`
  (here: `claude`, `codex`, `devin`); `model` is an id from
  `orca-ide agent models`. Add an agy/Gemini CLI entry only after that agent
  is installed and listed.
- **`daily_cap`:** `true` = paid Devin option, counts toward the daily
  limit; `false` = no cap (e.g. Devin `swe-2`). Use exact model names for
  uncapped options: Devin's short name `swe` resolves to the newest SWE
  (e.g. `swe-2.1`), which may not have the same unlimited usage. Put an uncapped option at the end
  of the lists so work never stops.
- **Profiles:** complete sets of lists. Create as many as you like.

---

## 3. Worker fallback rules

Applied by `orca-quota.sh pick <role>`, which the CTO and QA run **before
starting each worker**.

### 3.1 Preventive (before starting)
1. The script reads each provider's current usage (5h window and weekly; the
   higher one wins).
2. It walks the role's list in the active profile:
   - provider usage **≥ 95%** → skip;
   - option with `daily_cap: true` and Devin already at **3 paid uses
     today** → skip;
   - **unknown** usage → **not** skipped (counts as available).
3. It uses the first option left.
4. None left → the task goes to `orca:queued` with the reason.

### 3.2 Reactive (ran out mid-task)
If a worker stops with a limit error (rate limit, quota, 429, "usage
limit"):
1. The CTO stops that worker.
2. Runs `pick` again and reopens **the same attempt**, in the **same
   worktree and branch**, with the next option.
3. It does **not** count as a new attempt (`orca:attempt-N` stays).

### 3.3 Record
Every time an option is skipped, the CTO comments on the issue (in
Portuguese), e.g.: "dev-back rodando em agy/claude-sonnet-5.5: claude 96% ≥
95%". Paid Devin uses are counted with `orca-quota.sh mark devin`.

---

## 4. Bots: warning and manual switch

- A bot's agent does not change on its own. If its provider runs out, the
  bot stops.
- When `pick` sees Claude or Codex **≥ 90%**, the CTO comments **once per
  day** on the issue asking to switch the affected bot's agent in Settings
  until the reset.
- To switch: the bot's screen in Orca → Agent → choose another one. Switch
  back when the quota resets.
- Suggestion to reduce risk: keep the bots on different providers (e.g.
  refiner and QA on Codex, CTO on Sonnet) and no bot on the provider that
  does most of the worker load.

---

## 5. Ready-made scenarios

| Situation | What to do |
|---|---|
| Normal day | Profile `default`. Nothing to do: fallback handles the peaks. |
| Claude near the end of the week | Nothing for workers (they skip Claude). If the CTO uses Claude, switch its agent on screen when the 90% warning arrives. |
| All tokens ran out | `orca-quota.sh profile economy` (workers on Devin SWE) and, on each bot's screen, agent Devin SWE. |
| Quota reset | `orca-quota.sh profile default` and switch the bots' agents back. |
| I want a different model for a role | Edit the role's list in `orca-models.json`. |
| Stop spending paid Devin | `devin_paid_uses_per_day: 0` (uncapped options still apply). |

---

## 6. Commands

```
orca-quota.sh profile              # active and available profiles
orca-quota.sh profile economy      # switch profile
orca-quota.sh status               # % used per provider, paid Devin uses today
orca-quota.sh pick dev-back        # which option would be used now, and why
ORCA_QUOTA_FORCE_claude=96 orca-quota.sh pick senior   # simulate Claude at the limit
```

---

## 7. Known limitations

- **Usage reading:**
  - Claude: read through the endpoint Claude Code's `/status` uses (not a
    public API; it may change).
  - Codex: only with a reader installed (e.g. `codex-cli-usage`); may need
    adjusting.
  - agy and Devin: **not read** (stay "unknown"). For them only the reactive
    fallback (3.2) and Devin's daily cap apply.
- **Same model, different behavior:** Sonnet through Claude Code, agy and
  Devin use different tools. Confirm in phase 7b that all of them read the
  repository's `AGENTS.md`.
- **Claude quota inside agy** is separate and usually tight: treat it as a
  reserve.
- The `agent`/`model` names in the example file are assumptions until phase
  1 of `VALIDATION.md`.
