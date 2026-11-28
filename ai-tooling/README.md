# AI tooling

Agent-neutral Markdown shared by Claude Code, Codex, pi and OpenCode. Keeping it
in dotfiles means it survives losing the EFS volume.

| Path | What it is |
| --- | --- |
| `AGENTS.md` | Global personal instructions for every agent. |
| `skills/` | Personal skills; see [`skills/README.md`](skills/README.md). |

`post-start-install.sh` links these into each agent's config:

- `~/AGENTS.md` → `ai-tooling/AGENTS.md`, and `~/.claude/CLAUDE.md`,
  `~/.codex/AGENTS.md`, `~/.pi/agent/AGENTS.md` and
  `~/.config/opencode/AGENTS.md` → `~/AGENTS.md`
- `skills/<name>` → `~/.claude/skills`, `~/.codex/skills` and `~/.pi/agent/skills`

Edit the files here, then commit and push so new environments pick them up.
