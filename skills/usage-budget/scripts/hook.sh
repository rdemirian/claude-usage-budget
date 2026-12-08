#!/bin/bash
# Claude Code hook that feeds usage limits into Claude's context.
#
# UserPromptSubmit: always injects a one-line usage summary.
# PostToolUse:      injects only when this session's band gets worse
#                   (e.g. yellow -> orange), so long autonomous turns
#                   still learn about it mid-work without noise.

DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_DIR="$HOME/.claude/usage-limits"
mkdir -p "$STATE_DIR/bands"

input=$(cat)
event=$(printf '%s' "$input" | jq -r '.hook_event_name // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')

band=$("$DIR/usage.sh" --session "$sid" --band-only)
rank() { case "$1" in green) echo 1;; yellow) echo 2;; orange) echo 3;; red) echo 4;; *) echo 0;; esac; }

band_file="$STATE_DIR/bands/${sid:-default}"
prev=$(cat "$band_file" 2>/dev/null)
echo "$band" > "$band_file"

emit() {
  jq -n --arg ev "$event" --arg ctx "$1" \
    '{hookSpecificOutput: {hookEventName: $ev, additionalContext: $ctx}}'
}

case "$event" in
  UserPromptSubmit)
    emit "$("$DIR/usage.sh" --session "$sid" --brief)"
    ;;
  PostToolUse)
    if [ "$(rank "$band")" -gt "$(rank "$prev")" ] && [ "$(rank "$band")" -ge 3 ]; then
      emit "$("$DIR/usage.sh" --session "$sid" --brief) (Usage band just rose from ${prev:-unknown} to $band mid-task.)"
    fi
    ;;
esac
exit 0
