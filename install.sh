#!/bin/bash
# Installer for usage-budget.
#
#   ./install.sh                  Full install: skill, hooks, and status line
#   ./install.sh --statusline-only  Status line only (use this with the plugin)
#   ./install.sh --uninstall      Remove everything this script added
#
# Add --force to replace a status line you already have.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
CLAUDE="$HOME/.claude"
SETTINGS="$CLAUDE/settings.json"
SKILL_DIR="$CLAUDE/skills/usage-budget"
BIN_DIR="$CLAUDE/usage-limits/bin"
STATUSLINE="$BIN_DIR/statusline.sh"
HOOK="$SKILL_DIR/scripts/hook.sh"

mode="full" force=0
for a in "$@"; do
  case "$a" in
    --statusline-only) mode="statusline" ;;
    --uninstall) mode="uninstall" ;;
    --force) force=1 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $a" >&2; exit 1 ;;
  esac
done

command -v jq >/dev/null || { echo "jq is required. Install it (e.g. 'brew install jq' or 'apt install jq') and re-run." >&2; exit 1; }

mkdir -p "$CLAUDE"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak.usage-budget.$(date +%Y%m%d%H%M%S)"

edit_settings() { # jq filter, args...
  local filter=$1; shift
  jq "$@" "$filter" "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
}

if [ "$mode" = "uninstall" ]; then
  edit_settings '
    (if (.statusLine.command // "") == $sl then del(.statusLine) else . end)
    | if .hooks then
        .hooks |= with_entries(.value |= map(select(([.hooks[]?.command] | index($hk)) | not)))
        | .hooks |= with_entries(select(.value | length > 0))
        | (if .hooks == {} then del(.hooks) else . end)
      else . end' --arg sl "$STATUSLINE" --arg hk "$HOOK"
  rm -rf "$SKILL_DIR" "$BIN_DIR"
  echo "Removed usage-budget. Snapshots in $CLAUDE/usage-limits were kept; delete that folder if you want them gone."
  exit 0
fi

# Status line (both modes)
mkdir -p "$BIN_DIR"
cp "$SRC/skills/usage-budget/scripts/statusline.sh" "$STATUSLINE"
chmod +x "$STATUSLINE"
existing=$(jq -r '.statusLine.command // empty' "$SETTINGS")
if [ -n "$existing" ] && [ "$existing" != "$STATUSLINE" ] && [ "$force" -ne 1 ]; then
  echo "You already have a status line: $existing"
  echo "Left it alone. Usage data is only collected by the usage-budget status line,"
  echo "so re-run with --force to replace yours (your settings were backed up)."
else
  edit_settings '.statusLine = {type: "command", command: $sl, padding: 0}' --arg sl "$STATUSLINE"
  echo "Status line installed."
fi

if [ "$mode" = "full" ]; then
  rm -rf "$SKILL_DIR"
  mkdir -p "$SKILL_DIR"
  cp -R "$SRC/skills/usage-budget/." "$SKILL_DIR/"
  chmod +x "$SKILL_DIR"/scripts/*.sh
  edit_settings '
    def add($ev; $entry):
      .hooks[$ev] = (((.hooks[$ev] // []) | map(select(([.hooks[]?.command] | index($hk)) | not))) + [$entry]);
    add("UserPromptSubmit"; {hooks: [{type: "command", command: $hk, timeout: 5}]})
    | add("PostToolUse"; {matcher: "*", hooks: [{type: "command", command: $hk, timeout: 5}]})' --arg hk "$HOOK"
  echo "Skill and hooks installed."
fi

echo "Done. Start a new Claude Code session (or keep using this one) and send a message: the status line fills in after Claude's first reply."
