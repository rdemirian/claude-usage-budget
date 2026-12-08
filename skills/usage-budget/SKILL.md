---
name: usage-budget
description: Plan work around the user's Claude plan usage limits (5-hour and 7-day windows) so tasks finish cleanly without hitting the limit mid-change and without stopping early. Use before starting any large or multi-step task, before spawning subagents or workflows, when a "[usage-budget]" note shows ORANGE or RED, or when the user asks about usage, limits, budget, or how much is left.
---

# Usage budget

The user's Claude plan has two rolling limits: a **5-hour window** and a **7-day window**. If one runs out mid-task, the work stops wherever it happens to be: half-edited files, a broken build, a migration only partly applied. Your job is to size and order the work so that every stopping point is a clean one, and to use the headroom you have instead of quitting early.

## Where the numbers come from

- A hook adds a `[usage-budget]` line to the context on every user prompt. It names the band (GREEN, YELLOW, ORANGE, RED, or UNKNOWN), the percentage used in each window, and the time until each one resets.
- The same hook adds the line again during a long turn if the band gets worse (to ORANGE or RED).
- For the full picture, including how far through each window we are, run:
  `scripts/usage.sh` (in this skill's base directory). On Windows without Git Bash: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/usage.ps1`
- The numbers are a snapshot taken when the status line last refreshed. Treat them as approximate. A snapshot older than about 10 minutes is flagged.

## Planning rules

**1. Check before big work.** Before a multi-file change, a refactor, a migration, or spawning subagents or workflows, check the band. Then estimate the cost roughly:
- Small task (a few reads and edits): about 1–3% of the 5h window
- Medium task (a feature across several files, with tests): about 5–15%
- Large task (a broad refactor, many subagents, long research): 20% or more. A workflow or a fan-out of agents can cost several times that.

These are rough priors. Recalibrate by checking usage.sh before and after a chunk of work.

**2. Break work into units that each leave things consistent.** A unit ends with code that builds and runs, tests passing (or at least no worse than before), and work saved or committed if the user commits. Never leave a half-applied change between units. Do the riskiest or most valuable unit first.

**3. Act on the band:**

| Band | 5h/7d used | What to do |
|---|---|---|
| GREEN | under 50% | Do the full task properly. **Don't cut scope, skip verification or stop early to "save usage".** Unused headroom is wasted. |
| YELLOW | 50–75% | Go ahead. Be efficient: targeted reads, grep before opening whole files, fewer or smaller subagents. Checkpoint after each unit. |
| ORANGE | 75–90% | Finish the unit in progress and leave it consistent. Don't start a new large unit, and don't spawn subagents or workflows. If work remains, write a handoff note (see below) and tell the user. |
| RED | 90% or more | Wrap up now. Get files to a consistent state, save the work, write the handoff note. Don't start anything new. |
| UNKNOWN | — | No data (not a Pro/Max plan, or no response yet). Work normally and checkpoint at natural boundaries. |

The band reflects the **worse** of the two windows. If the 5-hour window is high but resets within about 30 minutes, say so: the user may prefer to wait for the reset than to stop. If the 7-day window is high, warn early, because that limit lasts for days.

**4. Weigh the work against the remaining budget.** If the estimate for the remaining work clearly exceeds what's left, say so up front and propose an order that delivers the most valuable complete pieces first. Don't silently start something that can't finish.

**5. Keep going when the budget allows.** If the band is GREEN or YELLOW and the task isn't done, keep working. Don't end a turn with "want me to continue?" when the budget allows finishing.

## Handoff note

When you stop with work left (ORANGE, RED, or by choice), write `HANDOFF.md` in the project root, or append to it if it exists. If the project is not a repository, put it in the working directory. Include:

- **Goal**: the overall task, in one or two lines
- **Done**: what's complete and verified, with file paths
- **State**: anything partial, and confirmation that the tree is consistent (it builds, tests pass)
- **Next**: exact, ordered next steps a fresh session can follow without re-investigating
- **Gotchas**: decisions made, dead ends ruled out, commands that matter
- **Usage**: band when you stopped and when the limiting window resets

Then tell the user in one line where the note is and when the limit resets.

## When the user asks "how much do I have left?"

Run `scripts/usage.sh` and report the two windows, their reset times, and what that means for the current task.
