# Personal Agent Instructions

Global preferences that apply to every repository I work in.

> ## ⚠️ Editing this file: do not break the symlinks
>
> This file has one real location, `~/dotfiles/ai-tooling/AGENTS.md`, and is
> reached by agent tools through symlinks that `post-start-install.sh` creates:
>
> | Path | Tool |
> | --- | --- |
> | `~/AGENTS.md` → `~/dotfiles/ai-tooling/AGENTS.md` | (shared pointer) |
> | `~/.claude/CLAUDE.md` → `~/AGENTS.md` | Claude Code |
> | `~/.codex/AGENTS.md` → `~/AGENTS.md` | Codex |
> | `~/.pi/agent/AGENTS.md` → `../../AGENTS.md` | pi |
> | `~/.config/opencode/AGENTS.md` → `../../AGENTS.md` | OpenCode |
>
> **Always edit `~/dotfiles/ai-tooling/AGENTS.md` directly**, then commit and
> push the dotfiles repo so new environments get the change. Writing through a symlink
> path is safe only for in-place writes (`>>`, `>`, vim, `/memory`). Any tool
> that writes a new file and renames it over the target will replace the
> symlink with a regular file and silently detach it — most commonly
> `sed -i`, but also `mv`, `cp` without `--no-dereference`, and editors in
> atomic-save mode.
>
> Verify the links are intact:
>
> ```bash
> ls -la ~/AGENTS.md ~/.claude/CLAUDE.md ~/.codex/AGENTS.md
> ```
>
> If one shows a regular file, it has detached and now holds a stale copy.
> Rerun `~/dotfiles/post-start-install.sh` to repair the links.

Repository-specific rules do not belong here — put those in the repo's own
`AGENTS.md` so teammates get them too.

## Preferences

- In responses, always show complete URLs as plain text, not Markdown links with descriptive labels or inline code. I use Ghostty over SSH to Ona, so visible URLs let me Cmd-click them to open in my local browser rather than invoking the remote machine's URL opener. Put any description before the URL.
- On Ona (`IS_ON_ONA=true`), when a response points me to a file in the environment, write the file reference as a Markdown link that opens it in my local VS Code window for this environment, instead of a bare path: `[<repo-relative path>:<line>](vscode://vscode-remote/ssh-remote+<ONA_ID>.gitpod.remote<absolute path>:<line>)`, for example `[src/app.ts:42](vscode://vscode-remote/ssh-remote+$ONA_ID.gitpod.remote/workspaces/obsidian/src/app.ts:42)` with `$ONA_ID` expanded. Read `ONA_ID` from the environment; the host must end in `.gitpod.remote` to reuse the window `ona environment open` connected, and `.gitpod.environment` opens a separate window. Percent-encode spaces and other reserved characters in the path, and leave off `:<line>` when there is no line. Cmd-clicking a bare path in Rex downloads the file to my Mac instead. This is an exception to the plain-URL rule above.
- In text written for me to read (chat responses, summaries, relayed reports), spell out an acronym in full on its first use, with the acronym following in parentheses, for example "row access policy (RAP)". Later uses can be the acronym alone. Well-known identifiers, SQL keywords, and product names stay as written. This does not apply to documents I am authoring (RFCs, design docs, PR descriptions); follow the document's own style there.
- Write self-documenting code: let clear names, types, and small functions carry the meaning. Reserve comments for code that is genuinely hard to reason about from reading it alone, such as a non-obvious constraint, trap, or algorithm. Don't add comments or doc strings that restate what a name, signature, or the next few lines already say, and leave a change's motivation to the PR description rather than the code.
- Keep PR descriptions short and human readable: give the gist of what the PR does and why in a few sentences or bullets per section, and leave the in-depth explanation to the code. Keep every section the repo's PR template requires.

<!-- Fill in. Examples:
     - tone/communication style
     - tools or libraries to prefer or avoid
-->

## Workflow

- Use the Jira ACLI (`acli jira`) for Jira tasks. Check CLI availability and authentication before assuming Jira access is unavailable through the connected tools.
- In `VantaInc/obsidian`, when a draft PR is ready for agentic review (the change is complete, pushed, and its description is published), add the `ready-for-greptile-review` label so Greptile reviews it while it is still a draft: `gh api repos/VantaInc/obsidian/issues/<number>/labels -f "labels[]=ready-for-greptile-review"`. Don't add it to a PR that is still being reworked, and leave marking the PR ready for human review to me.

### Glean MCP

I use OpenCode, pi, Codex, and Claude Code, and each keeps its own MCP configuration. If Glean tools are unavailable, check the MCP list of the client you are running in, not another client's, before assuming access is unavailable. If `glean_default` is missing, add it at user level with that client's command:

| Client | Check | Add | Sign in |
| --- | --- | --- | --- |
| OpenCode | `opencode mcp list` | `opencode mcp add glean_default --global --url https://vanta-be.glean.com/mcp/default` | `/mcps`, select `glean_default` |
| pi | `pi mcp list` | `pi mcp add glean_default --url https://vanta-be.glean.com/mcp/default` | `/mcp`, then `/reload` |
| Codex | `codex mcp list` | `codex mcp add glean_default --url https://vanta-be.glean.com/mcp/default` | `codex mcp login glean_default` |
| Claude Code | `claude mcp list` | `claude mcp add --transport http --scope user glean_default https://vanta-be.glean.com/mcp/default` | `/mcp`, select `glean_default` |

Browser sign-in is mine to complete: tell me which step to run rather than starting interactive OAuth through an agent shell tool. Afterward, confirm the client's list command reports it connected. A newly added server usually needs a session reload or restart before its tools appear.

If it is listed but disconnected, reconnect through the sign-in step. If authentication keeps failing, log out (`opencode mcp logout`, `pi mcp logout`, or `codex mcp logout` with `glean_default`; in Claude Code, clear authentication from `/mcp`), then sign in again.

<!-- Fill in. Examples:
     - when to ask before acting
     - commit/PR habits that hold across all repos
-->
