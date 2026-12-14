# Agent skills

Personal skills shared by Claude Code, Codex, pi and OpenCode. Each folder
holds a `SKILL.md` in the common agent-skills format.

| Skill | What it does |
| --- | --- |
| `check-in` | A sweep of GitHub PRs, Slack and Google Docs comments: what's waiting on me and what I'm waiting on. It writes one tab per day into a Claude Doc, and items I tick there never come back. |
| `pr-review-roundup` | Adds a tab per run to one Claude Doc, reviewing every PR where I'm requested by name and haven't responded: a focus brief per PR scoped to my team's files, comments drafted in my voice (posted only with my approval), lint/AGENTS.md/Greptile candidates, then a who's-waiting-on-whom list of PRs I already reviewed. `review-voice.md` holds my distilled review style; `export-my-reviews.sh` regenerates the corpus behind it. |
| `oncall-handoff` | Prepares my on-call handoff: a draft on-call log entry grouping the shift's Datadog alerts by cause, with links; what to focus on from the on-call dashboard against the previous shift; two LangSmith agent traces worth reviewing; and Jira tasks for traces I mark unsound, with my approval. |
| `pr-review-tabs` | Opens one Rex tab per PR waiting on my review, runs a read-only reviewer agent in each, and sorts the tabs by review effort. |
| `gws-shared`, `gws-docs`, `gws-docs-write`, `gws-drive` | Read and edit Google Docs and Drive with the `gws` CLI. Copied unchanged from https://github.com/googleworkspace/cli/tree/v0.22.5/skills (Apache-2.0, see `gws-shared/LICENSE`); keep the version in step with the one `agent-integrations-setup.sh` installs. |

## Installation

`post-start-install.sh` links every folder here into each agent's user skills
directory:

- `~/.claude/skills/<name>` (Claude Code; OpenCode also reads this directory)
- `~/.codex/skills/<name>` (Codex)
- `~/.pi/agent/skills/<name>` (pi)

To add a skill, create `ai-tooling/skills/<name>/SKILL.md` and rerun
`post-start-install.sh`, or restart the environment.

## Configuration

This repository is public, so work-specific values stay out of it. The skills
read them from `~/.config/agent-skills.env`, a shell-style `KEY=value` file.
Values already set in the environment work too.
[`agent-skills.env.example`](agent-skills.env.example) lists every key.

Skills derive two values on their own: the GitHub login (`gh api user`) and the
display name (`git config user.name`).

### Option A: Ona user secret (recommended)

Store the whole file as one Ona user secret mounted at the path the skills
read. Ona then writes it into every new environment, so it survives losing
the EFS volume or the machine:

```sh
cp ai-tooling/skills/agent-skills.env.example /tmp/agent-skills.env   # then fill in the values
ona user secret create --name AGENT_SKILLS_ENV \
  --value-from-file /tmp/agent-skills.env \
  --file-path "$HOME/.config/agent-skills.env"
rm /tmp/agent-skills.env
```

To change a value later, run `ona user secret update` with the same flags.
New environments pick up the change, and running environments keep the old
file until they restart.

### Option B: Local file

```sh
mkdir -p ~/.config
cp ai-tooling/skills/agent-skills.env.example ~/.config/agent-skills.env   # then fill in the values
```

This only lasts as long as the machine's home directory.

## Missing values

When a key is empty, a skill names it, points to this README, and keeps going
with the checks that don't need it.
