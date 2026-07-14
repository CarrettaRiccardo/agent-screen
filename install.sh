#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
PREFIX=${AGENT_SCREEN_PREFIX:-"$HOME/.local"}
INSTALL_ROOT="$PREFIX/share/agent-screen"
BIN_DIR="$PREFIX/bin"

command -v swiftc >/dev/null 2>&1 || {
  echo "error: swiftc is required. Install Xcode Command Line Tools with: xcode-select --install" >&2
  exit 1
}

mkdir -p "$INSTALL_ROOT/bin" "$INSTALL_ROOT/lib" "$INSTALL_ROOT/skills" "$BIN_DIR"
swiftc -O -o "$INSTALL_ROOT/bin/agent-screen-capture" "$ROOT/src/capture.swift"
cp "$ROOT/bin/agent-screen" "$INSTALL_ROOT/bin/agent-screen"
cp "$ROOT/lib/file_server.py" "$ROOT/lib/proxy.py" "$ROOT/lib/live_worker.sh" "$INSTALL_ROOT/lib/"
rm -rf "$INSTALL_ROOT/skills/agent-screen"
cp -R "$ROOT/skills/agent-screen" "$INSTALL_ROOT/skills/agent-screen"
chmod +x "$INSTALL_ROOT/bin/agent-screen" "$INSTALL_ROOT/bin/agent-screen-capture" "$INSTALL_ROOT/lib/"*.sh "$INSTALL_ROOT/lib/"*.py
ln -sfn "$INSTALL_ROOT/bin/agent-screen" "$BIN_DIR/agent-screen"

install_skill() {
  local base=$1 dest="$1/agent-screen"
  mkdir -p "$base"
  if [ -e "$dest" ] && [ ! -L "$dest" ]; then
    echo "warning: $dest already exists; leaving it unchanged" >&2
    return
  fi
  ln -sfn "$INSTALL_ROOT/skills/agent-screen" "$dest"
}

install_skill "${CODEX_HOME:-$HOME/.codex}/skills"
install_skill "$HOME/.claude/skills"

echo
echo "AgentScreen installed."
echo "  CLI:   $BIN_DIR/agent-screen"
echo "  Skill: ${CODEX_HOME:-$HOME/.codex}/skills/agent-screen"
echo "  Skill: $HOME/.claude/skills/agent-screen"
echo
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
  echo "Add $BIN_DIR to PATH, then restart Codex or Claude."
fi
echo "Run: agent-screen doctor"

