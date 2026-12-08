# usage-budget for Claude Code

Claude Code can't see your plan's usage limits, so it can run into the 5-hour or weekly limit halfway through a change, or stop early when you had plenty left. **usage-budget** shows Claude your live usage so it can plan around it:

- **Finishes cleanly.** Work is split into units that each leave the code building and tests passing. Near the limit, Claude finishes the current unit and writes a `HANDOFF.md` instead of stopping mid-edit.
- **Doesn't quit early.** With plenty of headroom, Claude is told to do the full job rather than cut scope or ask "want me to continue?"
- **Warns you up front** when the remaining work won't fit in the budget, and points out when a reset is close.

```
my-app [Opus 5.5] ctx 12% │ 5h 34% ↻3h10m │ 7d 61% ↻2d11h
```

> Requires a Claude **Pro or Max** plan, because Claude Code only reports rate limits for those plans, Works on macOS and Linux (needs `bash` and `jq`), and on Windows in **beta** (needs only the PowerShell that comes with Windows).

## How it works

1. **Status line.** Claude Code sends usage data to the status line on each refresh. This status line displays it and saves a snapshot to `~/.claude/usage-limits/`.
2. **Hooks.** On every prompt, a one-line note is added to Claude's context:
   `[usage-budget] YELLOW: 5h 34% (resets in 3h 10m), 7d 61% (resets in 2d 11h) ...`
   During a long run of tool calls, the note is added again only if usage moves up to ORANGE or RED.
3. **Skill.** `usage-budget` tells Claude what to do in each band:

| Band | Used (worse of 5h / 7d) | Claude will… |
|---|---|---|
| GREEN | < 50% | do the full task properly, without stopping early |
| YELLOW | 50–75% | proceed efficiently and checkpoint after each unit |
| ORANGE | 75–90% | finish the current unit, start nothing large, write a handoff if work remains |
| RED | ≥ 90% | wrap up now: leave a consistent state, save, write a handoff |

## Using it

You don't have to do anything. Once it's installed, every prompt carries your current usage and Claude adjusts on its own. A few things you can also do:

- **Get the full report:** type `/usage-budget`, or ask "how much do I have left?".
- **Plan a big job:** say "plan this around my usage" before something large, so Claude sizes the work up front and does the most valuable parts first.
- **Pick up after a limit:** once the limit resets, start a session in the same project and say "continue from HANDOFF.md".

## Install

### Option A: plugin (skill + hooks), plus the status line

In Claude Code:

```
/plugin marketplace add rdemirian/claude-usage-budget
/plugin install usage-budget@usage-budget
```

Plugins can't set the status line, so install that separately:

```bash
git clone https://github.com/rdemirian/claude-usage-budget.git
cd claude-usage-budget && ./install.sh --statusline-only
```

### Option B: everything with the script

```bash
git clone https://github.com/rdemirian/claude-usage-budget.git
cd claude-usage-budget && ./install.sh
```

This copies the skill to `~/.claude/skills/usage-budget`, adds the hooks and status line to `~/.claude/settings.json`, and backs that file up first. Run it again to update. Don't use both options at once, or the hooks will run twice.

**Already have a status line?** The installer leaves it alone and tells you. Usage data is only collected through the usage-budget status line, so re-run with `--force` to replace yours.

### Windows (beta)

Windows support is in testing on the `windows-support` branch. It uses PowerShell versions of the scripts, so you don't need Git Bash, `jq` or Node. In PowerShell, run:

```powershell
git clone -b windows-support https://github.com/rdemirian/claude-usage-budget.git
cd claude-usage-budget
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

The `-StatuslineOnly`, `-Uninstall` and `-Force` options work like the bash installer's.

**Windows notes:**

- **PowerShell only.** The scripts run in the Windows PowerShell 5.1 that comes with Windows, through `powershell.exe`. Use `install.ps1` rather than the plugin: the plugin's hooks are bash scripts, which only run on Windows if you have Git for Windows and `jq`.
- **A short delay.** Every hook starts a new PowerShell process, which adds roughly 0.25–0.5 seconds after each tool call and when you send a prompt. The status line has the same startup cost, but it runs in the background.
- **Testing so far.** The scripts and installer have been tested in PowerShell 7 on macOS, but not yet on a real Windows machine or in Windows PowerShell 5.1.

If something doesn't work, please [open an issue](https://github.com/rdemirian/claude-usage-budget/issues) with the output of `powershell -ExecutionPolicy Bypass -File .\skills\usage-budget\scripts\usage.ps1`.

### Uninstall

```bash
./install.sh --uninstall          # or: /plugin uninstall usage-budget
.\install.ps1 -Uninstall          # Windows
```

## What it costs

Very little. Token counts are approximate (characters ÷ 4):

| Piece | When it costs anything | Approx. tokens |
|---|---|---|
| Status line | Never. It runs locally and Claude never sees it. | 0 |
| `[usage-budget]` note | Once per prompt you send | ~60 |
| Mid-task note | Only when usage moves up to ORANGE or RED, so at most a couple of times per session | ~70 each |
| Skill description | Always loaded so Claude knows the skill exists | ~100 |
| Full skill instructions | Only when Claude loads the skill (before big tasks, or at ORANGE/RED) | ~1,200, once per session |
| Running `usage.sh` | Only when Claude checks the full report | ~150 |

A typical turn uses several thousand to tens of thousands of tokens, so the note on each prompt adds well under 1%. A long session costs roughly 0.1% of a 5-hour window in total. The hook that runs after each tool call is a local script that takes a few milliseconds, and it adds nothing to Claude's context unless the usage band gets worse.

## Notes

- Usage numbers are a snapshot from the last status line refresh, so they're approximate. Snapshots older than 10 minutes are flagged as stale.
- The first prompt of a session shows `UNKNOWN`, because Claude Code reports rate limits only after its first reply.
- Snapshots stay on your machine in `~/.claude/usage-limits/`. Nothing is sent anywhere.
- You can tune the thresholds and per-task cost estimates in `skills/usage-budget/SKILL.md` and `scripts/usage.sh`.

## License

MIT
