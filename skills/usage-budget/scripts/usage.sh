#!/bin/bash
# Print the current Claude usage-limit snapshot in a form Claude can plan with.
#
# Usage: usage.sh [--session ID] [--brief] [--band-only]
#   --session ID  prefer that session's snapshot (falls back to latest)
#   --brief       one line, for hook injection
#   --band-only   print just the band: unknown|green|yellow|orange|red
#
# Data comes from the status line script (statusline.sh), which writes a
# snapshot each time Claude Code refreshes the status line.

STATE_DIR="$HOME/.claude/usage-limits"
session="" mode="full"
while [ $# -gt 0 ]; do
  case "$1" in
    --session) session="$2"; shift 2 ;;
    --brief) mode="brief"; shift ;;
    --band-only) mode="band"; shift ;;
    *) shift ;;
  esac
done

file="$STATE_DIR/latest.json"
[ -n "$session" ] && [ -f "$STATE_DIR/sessions/$session.json" ] && file="$STATE_DIR/sessions/$session.json"

if [ ! -f "$file" ]; then
  case "$mode" in
    band) echo unknown ;;
    brief) echo "[usage-budget] No usage data yet (status line has not reported). Limits unknown: work normally, checkpoint at natural boundaries." ;;
    *) echo "No usage snapshot found at $file. Is the usage-budget status line installed in ~/.claude/settings.json?" ;;
  esac
  exit 0
fi

jq -r --argjson now "$(date +%s)" --arg mode "$mode" '
  def win($w; $len):
    if $w == null or $w.used_pct == null then null
    else
      ( if $w.resets_at != null and $w.resets_at <= $now then 0 else $w.used_pct end ) as $pct
      | ( if $w.resets_at != null and $w.resets_at > $now then ($w.resets_at - $now) else null end ) as $left
      | ( if $left != null then (($len - $left) / $len * 100) else null end ) as $pace
      | { pct: ($pct | round), left: $left, pace: ($pace | if . == null then null else round end),
          reset_passed: ($w.resets_at != null and $w.resets_at <= $now) }
    end;
  def dur($s):
    if $s == null then "unknown"
    elif $s >= 86400 then "\($s/86400|floor)d \(($s%86400)/3600|floor)h"
    elif $s >= 3600 then "\($s/3600|floor)h \(($s%3600)/60|floor)m"
    else "\($s/60|floor)m" end;
  def band($p):
    if $p == null then "unknown" elif $p >= 90 then "red" elif $p >= 75 then "orange"
    elif $p >= 50 then "yellow" else "green" end;
  def rank($b): {"unknown":0,"green":1,"yellow":2,"orange":3,"red":4}[$b];

  win(.five_hour; 18000) as $f
  | win(.seven_day; 604800) as $s
  | ($now - .captured_at) as $age
  | ([band($f.pct // null), band($s.pct // null)] | max_by(rank(.))) as $b
  | ({
      unknown: "Limits unknown (not a Pro/Max plan, or no response yet this session). Work normally; checkpoint at natural boundaries.",
      green:   "Plenty of headroom. Do the full task properly; do not cut scope or stop early.",
      yellow:  "Moderate usage. Proceed, but prefer efficient approaches (targeted reads, fewer subagents) and checkpoint after each unit of work.",
      orange:  "High usage. Finish the current unit of work and commit/save it. Do not start large new work; avoid subagents/workflows. Write a handoff note if more remains.",
      red:     "Near the limit. Wrap up NOW: bring files to a consistent, working state, save/commit, and write a handoff note with exact next steps. Start nothing new."
    }[$b]) as $advice
  | ($f | if . == null then "5h n/a" else "5h \(.pct)% (resets in \(dur(.left)))" end) as $fs
  | ($s | if . == null then "7d n/a" else "7d \(.pct)% (resets in \(dur(.left)))" end) as $ss
  | (if $age > 600 then " Snapshot is \(dur($age)) old." else "" end) as $stale
  | if $mode == "band" then $b
    elif $mode == "brief" then
      "[usage-budget] \($b | ascii_upcase): \($fs), \($ss), context \(.context_used_pct // "?" | if type == "number" then round else . end)% used.\($stale) \($advice)"
    else
      [ "Claude usage limits (\($b | ascii_upcase))",
        "  5-hour window : \($f | if . == null then "not reported" else "\(.pct)% used, resets in \(dur(.left))\(if .pace != null then ", \(.pace)% of window elapsed" else "" end)" end)",
        "  7-day window  : \($s | if . == null then "not reported" else "\(.pct)% used, resets in \(dur(.left))\(if .pace != null then ", \(.pace)% of window elapsed" else "" end)" end)",
        "  Context       : \(.context_used_pct // "?" | if type == "number" then round else . end)% of \(.context_size // "?") tokens",
        "  Model         : \(.model // "?")",
        "  Snapshot age  : \(dur($age))",
        "",
        "Guidance: \($advice)"
      ] | join("\n")
    end
' "$file"
