# Mac scripts for Rex and Ona

These scripts run on the Mac, not in an Ona workspace.

| Script | What it does |
| --- | --- |
| [`ona-start-all.sh`](#ona-start-allsh-start-every-ona-environment) | Starts all your unarchived Ona environments and prints each one's Rex tailnet URL or Tailscale sign-in link. |

## `ona-start-all.sh`: start every Ona environment

This script replaces running `ona environments ssh <name>` once per workspace
each morning. It starts every unarchived environment you own in one command.
Then it makes sure each one's Rex server is running and prints either its
tailnet URL or the Tailscale sign-in link the server is waiting on:

```
[data-share-rfc-review] rex tailnet url:
  https://dsauerbrun-data-share-rfc-review-rex.alpaca-tet.ts.net
[kill-rexurrect] rex: Tailscale sign-in needed: https://login.tailscale.com/a/...
```

### Requirements

- `ona` on `PATH` and signed in.
- `jq` on `PATH`. macOS 15 ships `jq` at `/usr/bin/jq`; on older
  versions, `brew install jq`.

### Install

Link it onto your `PATH` so edits in this checkout take effect right away:

```bash
ln -sf "$PWD/rex/mac/ona-start-all.sh" ~/.local/bin/ona-start-all   # from the dotfiles root
```

### Usage

```
ona-start-all [--dry-run] [--rex-only] [--no-rex] [--dont-wait] [ona start flags...]
```

| Option | Effect |
| --- | --- |
| _(none)_ | Start every stopped, unarchived environment and wait for it, then report Rex for every running one. |
| `--dry-run`, `-n` | List the environments that would be started, and change nothing. |
| `--rex-only` | Start nothing. Just report Rex for the environments already running. |
| `--no-rex` | Start the environments but skip the Rex check. |
| `--dont-wait` | Return as soon as the starts are requested. This skips the Rex check, since the environments are not up yet. |
| anything else | Passed through to `ona environments start`, e.g. `--logs`. |

| Environment variable | Default | Effect |
| --- | --- | --- |
| `REX_POLL_SECONDS` | `180` | How long to wait for each environment's Rex server before giving up on it. |

### How it works

1. **Find environments.** Run `ona environments list -o json` and keep the
   ones with no `metadata.archivedAt`.
2. **Start.** Pass every one that is not already running, starting, creating
   or updating to a single `ona environments start`, which takes several
   environments at once and waits until they are up.
3. **Check Rex.** For each running environment, in parallel, run a short
   snippet in the workspace with `ona environments exec`. It does what the
   SSH-login block in `../../.zshrc` does:
   - If no Rex server is running, it launches `~/dotfiles/rex-setup.sh`
     detached and reports pending. Setup can take minutes, longer than an
     `exec` call is allowed to run.
   - If the server is running, it reads `rex server status`. An
     `authenticate:` line means Tailscale needs a sign-in. An
     `https: https://...` line is the tailnet URL. Anything else means the
     certificate is still pending.

   The Mac repeats the check every 5 seconds until it gets a URL or a sign-in
   link, or `REX_POLL_SECONDS` runs out.
4. **Print.** Results are collected per environment and printed together in
   order, so parallel output never interleaves.

`ona environments exec` joins its arguments into one `sh -c` string, which
mangles a multi-line script. So the snippet is sent base64-encoded and decoded
in the workspace: `echo <b64> | base64 -d | bash -l`.

### Troubleshooting

- `not ready after 180s`: the workspace's setup is still running or failed.
  SSH in with `ona environments ssh <name>`, which prints the same Rex status,
  or read `/tmp/rex-setup.log` in the workspace.
- `rex: not installed in this environment`: the workspace has neither `rex`
  nor `~/dotfiles/rex-setup.sh`. Check that it was created with these
  dotfiles.
