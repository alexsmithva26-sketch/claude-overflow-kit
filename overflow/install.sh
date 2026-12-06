#!/usr/bin/env bash
# Installs the claude-overflow CLI and the switch-billing Claude Code skill.
set -euo pipefail
cd "$(dirname "$0")"

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
SKILL_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/switch-billing"

mkdir -p "$BIN_DIR" "$SKILL_DIR"
install -m 0755 bin/claude-overflow "$BIN_DIR/claude-overflow"
install -m 0644 skills/switch-billing/SKILL.md "$SKILL_DIR/SKILL.md"

# Register the StopFailure hook (fires when a turn fails on a usage limit).
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
HOOK_CMD="$BIN_DIR/claude-overflow hook"
if command -v jq >/dev/null 2>&1; then
  [[ -f "$SETTINGS" ]] || echo '{}' > "$SETTINGS"
  if jq -e --arg c "$HOOK_CMD" '[.hooks.StopFailure[]?.hooks[]?.command] | index($c)' "$SETTINGS" >/dev/null; then
    echo "Hook already registered in $SETTINGS"
  else
    cp "$SETTINGS" "$SETTINGS.claude-overflow-backup"
    tmp="$(mktemp)"
    jq --arg c "$HOOK_CMD" '.hooks.StopFailure = ((.hooks.StopFailure // []) + [{"matcher":"rate_limit","hooks":[{"type":"command","command":$c}]}])' "$SETTINGS" > "$tmp"
    mv "$tmp" "$SETTINGS"
    echo "Registered usage-limit hook in $SETTINGS (backup: $SETTINGS.claude-overflow-backup)"
  fi
else
  echo "jq not found - add this hook to $SETTINGS by hand:"
  echo "  \"hooks\": {\"StopFailure\": [{\"matcher\": \"rate_limit\", \"hooks\": [{\"type\": \"command\", \"command\": \"$HOOK_CMD\"}]}]}"
fi

echo "Installed $BIN_DIR/claude-overflow"
echo "Installed skill to $SKILL_DIR"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "Add $BIN_DIR to your PATH." ;; esac
echo "Next: claude-overflow setup"
