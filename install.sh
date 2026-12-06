#!/bin/sh
# Installs both halves:
#   overflow/  claude-overflow: keep a conversation going on your next Claude account at a usage limit
#   touchbar/  Touchbar Claude: Claude on the MacBook Touch Bar, with usage and which account is next
#
#   ./install.sh            both, Touch Bar app started now
#   ./install.sh --login    both, Touch Bar app also starts at login
#   ./install.sh overflow   only claude-overflow (any Mac or Linux)
set -e
cd "$(dirname "$0")"

./overflow/install.sh
[ "$1" = "overflow" ] && exit 0

if [ "$(uname)" != "Darwin" ]; then
  echo "Skipping Touchbar Claude: it needs macOS."
  exit 0
fi
if [ "$1" = "--login" ]; then ./touchbar/install.sh --login; else ./touchbar/install.sh; fi

echo
echo "Next: claude-overflow account add <name>   (signs in your second Claude account)"
echo "Then start Claude with: claude-overflow run"
