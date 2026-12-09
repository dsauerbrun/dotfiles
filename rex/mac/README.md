# Mac scripts for Rex and Ona

These scripts run on the Mac, not in an Ona workspace.

| Script | What it does |
| --- | --- |
| [`ona-start-all.sh`](#ona-start-allsh-start-every-ona-environment) | Starts all your unarchived Ona environments and prints each one's Rex tailnet URL or Tailscale sign-in link. |
| [`sync-ona-hosts.sh`](#sync-ona-hostssh-sync-ona-rex-servers-into-rex-hosts) | Adds the Rex servers on your tailnet to `rex hosts`, so they show up in the Rex client. |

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

## `sync-ona-hosts.sh`: sync Ona Rex servers into `rex hosts`

`sync-ona-hosts.sh` runs on the Mac. It finds the Rex servers among your own
tailnet devices and adds each one to `rex hosts`, so a new Ona workspace shows
up in the Rex client without **File > Add Remote Host**. It removes the hosts
it added once their device leaves the tailnet.

On the Ona side, `../../rex-setup.sh` puts each workspace's Rex server on the
tailnet as `<owner>-<env>-rex`. That step still needs a one-time Tailscale
sign-in per workspace; this script only handles the client side.

### Requirements

- Tailscale running and signed in on the Mac. The script uses `tailscale` on
  `PATH`, or the CLI inside `/Applications/Tailscale.app`.
- `rex` and `jq` on `PATH`. macOS 15 ships `jq` at `/usr/bin/jq`; on older
  versions, `brew install jq`.

### Install

```bash
cd ~/dotfiles && git pull
./rex/mac/sync-ona-hosts.sh --dry-run    # preview
./rex/mac/install-sync-ona-hosts.sh      # run every minute and at login
```

`install-sync-ona-hosts.sh` writes a launchd agent,
`~/Library/LaunchAgents/com.dotfiles.rex-sync-ona-hosts.plist`, that points at
this checkout. Rerun it if you move the dotfiles. To uninstall:

```bash
launchctl bootout "gui/$(id -u)/com.dotfiles.rex-sync-ona-hosts"
rm ~/Library/LaunchAgents/com.dotfiles.rex-sync-ona-hosts.plist
```

### Usage

```
sync-ona-hosts.sh [--dry-run] [--prune-offline] [--status-file FILE]
```

| Option | Effect |
| --- | --- |
| `--dry-run` | Print the `rex hosts` commands instead of running them. |
| `--prune-offline` | Also remove hosts whose device is on the tailnet but offline, such as stopped workspaces. |
| `--status-file FILE` | Read `tailscale status --json` output from `FILE` instead of running Tailscale. |

| Environment variable | Default | Effect |
| --- | --- | --- |
| `REX_SYNC_PROBE_TIMEOUT` | `5s` | Time each probe may take. |
| `REX_SYNC_STATE_DIR` | `${XDG_STATE_HOME:-~/.local/state}/rex-sync-ona-hosts` | Where the state files live. |

### How it works

1. **List candidates.** Read `tailscale status --json` and keep the other
   devices owned by your Tailscale user. Other people's devices and tagged
   devices are never contacted.
2. **Probe.** For each online candidate that is not already managed or cached
   as not-Rex, run `rex -S https://<device> whoami --json` in parallel. A
   device is a Rex server when that succeeds, whatever it is named. This
   Mac's own Rex server, recognised by its `host_id`, is skipped.
3. **Add.** Add each new Rex server as a host, with the `server` icon,
   labelled with the device's tailnet name.
4. **Remove.** Remove a managed host when its device has left the tailnet, or
   is offline and `--prune-offline` was given.

#### State

Both files live in the state directory.

- `managed.tsv` lists the hosts this script added (`label`, `endpoint`). Only
  these are ever removed, so hosts you add by hand are left alone. A host you
  already had with the same label and endpoint is adopted. A server you already
  have under another label, such as one added in the Rex app, is skipped; the
  endpoint is compared without its `https://`.
- `not-rex.tsv` caches devices that answered but are not Rex, for 24 hours. A
  device is cached only on a definite answer: an HTTP error from another
  server, or a refused connection. A timeout or TLS failure is probed again on
  the next run, because a new Rex node can take up to a minute to get its
  HTTPS certificate.

Delete either file to start over; the next run rebuilds it.

### What happens when

| Situation | Result |
| --- | --- |
| A new workspace's Rex server comes online | Added on the next run, within a minute. |
| A workspace stops, or its Tailscale key expires | The host stays and works again when the node is back. Removed only with `--prune-offline`. |
| A device is deleted from the tailnet | The host is removed, then added again if the node signs back in. |
| The Mac's own Tailscale session is down | The run changes nothing. |
| A host you added by hand has the same label | That host is kept, and the discovered server is skipped with a warning. |
| A host you added by hand points at the same server under another label | That host is kept, and the discovered server is skipped. |

### Limits

- A Rex server is first found only while it is online, because an offline
  device cannot be probed.
- The Mac app has not always shown hosts added from the CLI. If the hosts
  appear in `rex hosts list` but not in the app, that is a Rex client gap,
  not this script.
- Each Ona workspace still needs its Tailscale sign-in before it can be found.

### Troubleshooting

- Logs from the launchd agent: `~/Library/Logs/rex-sync-ona-hosts.log`.
- A workspace is not found: check that its device appears in
  `tailscale status`, then run
  `rex -S https://<device>.alpaca-tet.ts.net whoami` by hand and read the
  error.
- A device was wrongly cached as not-Rex: remove its line from
  `not-rex.tsv`.
