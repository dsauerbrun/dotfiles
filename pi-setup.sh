#!/bin/bash
set -euo pipefail

export PATH="/usr/local/share/nvm/current/bin:$PATH"

if ! command -v pi >/dev/null; then
  if command -v npm >/dev/null; then
    npm install -g --ignore-scripts @earendil-works/pi-coding-agent
  else
    curl -fsSL https://pi.dev/install.sh | sh
  fi
fi

mkdir -p "$HOME/.pi/agent"
ln -sfn ../../AGENTS.md "$HOME/.pi/agent/AGENTS.md"

pi --version
