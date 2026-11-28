#!/bin/bash
set -euo pipefail

export PATH="/usr/local/share/nvm/current/bin:$HOME/.local/bin:$PATH"
agent_dir="$HOME/.pi/agent"

if ! command -v pi >/dev/null; then
  if command -v npm >/dev/null; then
    npm install -g --ignore-scripts @earendil-works/pi-coding-agent
  else
    curl -fsSL https://pi.dev/install.sh | sh
  fi
fi

mkdir -p "$agent_dir/skills"
ln -sfn ../../AGENTS.md "$agent_dir/AGENTS.md"

if command -v herdr >/dev/null; then
  herdr integration install pi
  mkdir -p "$agent_dir/skills/herdr"
  herdr --skill > "$agent_dir/skills/herdr/SKILL.md"
fi

pi --version
