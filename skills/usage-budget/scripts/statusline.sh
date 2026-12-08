#!/bin/bash
# Status line for Claude Code that also records a usage snapshot to disk,
# so hooks and the usage-budget skill can feed it back to Claude.
#
# Input: Claude Code's status JSON on stdin.
# Output: one status line on stdout. Side effect: snapshot files under
# ~/.claude/usage-limits/.

STATE_DIR="$HOME/.claude/usage-limits"
mkdir -p "$STATE_DIR/sessions"

input=$(cat)
now=$(date +%s)

# Keep the last raw payload for debugging field names.
printf '%s' "$input" > "$STATE_DIR/last-statusline-input.json"

# Normalise a reset time (epoch seconds, epoch ms, or ISO-8601) to epoch seconds.
snapshot=$(printf '%s' "$input" | jq -c --argjson now "$now" '
  def to_epoch:
    if . == null then null
    elif type == "number" then (if . > 100000000000 then (. / 1000 | floor) else . end)
    elif type == "string" then
      (try (
        sub("\\.[0-9]+"; "") as $s
        | ($s[0:19] + "Z" | fromdateiso8601) as $base
        | ($s[19:] | if . == "" or . == "Z" then 0
           else capture("(?<sign>[+-])(?<h>[0-9]{2}):?(?<m>[0-9]{2})")
                | ((.h | tonumber) * 3600 + (.m | tonumber) * 60) * (if .sign == "-" then -1 else 1 end) end) as $off
        | $base - $off
      ) catch null)
    else null end;
  def window($w):
    if $w == null then null
    else { used_pct: ($w.used_percentage // null), resets_at: ($w.resets_at | to_epoch) } end;
  {
    captured_at: $now,
    session_id: (.session_id // null),
    model: (.model.display_name // .model.id // null),
    cwd: (.workspace.current_dir // .cwd // null),
    context_used_pct: (.context_window.used_percentage // null),
    context_size: (.context_window.context_window_size // null),
    session_cost_usd: (.cost.total_cost_usd // null),
    five_hour: window(.rate_limits.five_hour),
    seven_day: window(.rate_limits.seven_day)
  }' 2>/dev/null)

if [ -n "$snapshot" ]; then
  sid=$(printf '%s' "$snapshot" | jq -r '.session_id // empty')
  tmp="$STATE_DIR/.latest.$$"
  printf '%s\n' "$snapshot" > "$tmp" && mv "$tmp" "$STATE_DIR/latest.json"
  if [ -n "$sid" ]; then
    printf '%s\n' "$snapshot" > "$STATE_DIR/sessions/$sid.json"
  fi
fi

# ---- Render ----
color_for() { # pct -> ANSI colour
  local p=${1%.*}
  if [ -z "$p" ]; then printf '\033[2m'; return; fi
  if   [ "$p" -ge 90 ]; then printf '\033[31m'
  elif [ "$p" -ge 75 ]; then printf '\033[33m'
  else printf '\033[2m'; fi
}
until_str() { # epoch -> "2h13m"
  local t=$1
  [ -z "$t" ] || [ "$t" = "null" ] && return
  local d=$(( t - now ))
  [ "$d" -le 0 ] && { printf 'now'; return; }
  local days=$(( d / 86400 )) h=$(( (d % 86400) / 3600 )) m=$(( (d % 3600) / 60 ))
  if [ "$days" -gt 0 ]; then printf '%dd%dh' "$days" "$h"
  elif [ "$h" -gt 0 ]; then printf '%dh%02dm' "$h" "$m"
  else printf '%dm' "$m"; fi
}
reset='\033[0m'

read -r model ctx f_pct f_reset s_pct s_reset < <(printf '%s' "${snapshot:-{\}}" | jq -r '
  [ (.model // "?" | gsub(" "; "_")),
    (.context_used_pct // "" | tostring | if . == "" then "-" else (tonumber | round | tostring) end),
    (.five_hour.used_pct // "" | tostring | if . == "" then "-" else (tonumber | round | tostring) end),
    (.five_hour.resets_at // "-" | tostring),
    (.seven_day.used_pct // "" | tostring | if . == "" then "-" else (tonumber | round | tostring) end),
    (.seven_day.resets_at // "-" | tostring) ] | join(" ")' 2>/dev/null)

model=${model//_/ }
dir=$(basename "$(printf '%s' "$snapshot" | jq -r '.cwd // empty' 2>/dev/null)" 2>/dev/null)

out="[$model]"
[ -n "$dir" ] && out="$dir $out"
if [ "$ctx" != "-" ] && [ -n "$ctx" ]; then
  out="$out $(color_for "$ctx")ctx ${ctx}%${reset}"
fi
if [ "$f_pct" != "-" ] && [ -n "$f_pct" ]; then
  r=$(until_str "$f_reset"); [ -n "$r" ] && r=" ↻$r"
  out="$out │ $(color_for "$f_pct")5h ${f_pct}%${r}${reset}"
fi
if [ "$s_pct" != "-" ] && [ -n "$s_pct" ]; then
  r=$(until_str "$s_reset"); [ -n "$r" ] && r=" ↻$r"
  out="$out │ $(color_for "$s_pct")7d ${s_pct}%${r}${reset}"
fi
printf '%b\n' "$out"
