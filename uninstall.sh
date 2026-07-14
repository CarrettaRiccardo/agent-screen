#!/bin/bash
set -euo pipefail

PREFIX=${AGENT_SCREEN_PREFIX:-"$HOME/.local"}
INSTALL_ROOT="$PREFIX/share/agent-screen"
BIN_LINK="$PREFIX/bin/agent-screen"

if [ -x "$BIN_LINK" ]; then "$BIN_LINK" stop >/dev/null 2>&1 || true; fi
rm -f "$BIN_LINK"

for dest in "${CODEX_HOME:-$HOME/.codex}/skills/agent-screen" "$HOME/.claude/skills/agent-screen"; do
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$INSTALL_ROOT/skills/agent-screen" ]; then
    rm -f "$dest"
  fi
done

rm -rf "$INSTALL_ROOT"
rm -rf "${AGENT_SCREEN_STATE_HOME:-$HOME/Library/Application Support/AgentScreen}"
rm -rf "${AGENT_SCREEN_MEDIA_HOME:-$HOME/Library/Caches/AgentScreen}"
echo "AgentScreen uninstalled."
