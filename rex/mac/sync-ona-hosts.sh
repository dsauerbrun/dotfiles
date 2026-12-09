#!/bin/bash
# Runs on the Mac. Finds the Rex servers among your own tailnet devices and
# mirrors them into `rex hosts`, so new workspaces show up in the Rex client
# without File > Add Remote Host. A device counts as a Rex server when
# `rex whoami` succeeds against https://<device>, whatever the device is named.
#
# Only hosts this script added (listed in its state file) are ever changed or
# removed. Written for the macOS system bash 3.2: no associative arrays.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: sync-ona-hosts.sh [--dry-run] [--prune-offline] [--status-file FILE]

  --dry-run         print the rex hosts commands instead of running them
  --prune-offline   also remove hosts whose device is on the tailnet but offline
                    (stopped workspaces); by default only devices that left the
                    tailnet are removed
  --status-file     read `tailscale status --json` output from FILE

Each host is labelled with its device's tailnet name.
EOF
}

dry_run=false
prune_offline=false
status_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=true ;;
    --prune-offline) prune_offline=true ;;
    --status-file) status_file="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

# launchd starts jobs with a minimal PATH.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

for tool in jq rex; do
  command -v "$tool" >/dev/null || { echo "sync-ona-hosts: $tool not found" >&2; exit 1; }
done

state_dir="${REX_SYNC_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/rex-sync-ona-hosts}"
managed_file="$state_dir/managed.tsv"   # label <TAB> endpoint
not_rex_file="$state_dir/not-rex.tsv"   # endpoint <TAB> epoch of last failed probe
not_rex_ttl_seconds=$((24 * 60 * 60))
probe_timeout="${REX_SYNC_PROBE_TIMEOUT:-5s}"
mkdir -p "$state_dir"
touch "$managed_file" "$not_rex_file"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

tailscale_status() {
  if [ -n "$status_file" ]; then
    cat "$status_file"
  elif command -v tailscale >/dev/null; then
    tailscale status --json
  else
    /Applications/Tailscale.app/Contents/MacOS/Tailscale status --json
  fi
}

run() {
  if $dry_run; then
    printf 'would run:'; printf ' %q' "$@"; echo
  else
    "$@"
  fi
}

lower() { tr '[:upper:]' '[:lower:]' <<<"$1"; }

status_json="$(tailscale_status)"
if [ "$(jq -r '.BackendState' <<<"$status_json")" != "Running" ]; then
  echo "sync-ona-hosts: Tailscale is not running on this Mac, skipping" >&2
  exit 0
fi

# label <TAB> endpoint <TAB> online, for every other device you own.
jq -r '
  .Self.UserID as $me
  | .Peer // {} | to_entries[] | .value
  | select(.UserID == $me and (.DNSName // "") != "")
  | (.DNSName | rtrimstr(".")) as $dns
  | [($dns | split(".")[0]), "https://\($dns)", (.Online | tostring)] | @tsv
' <<<"$status_json" >"$work_dir/devices.tsv"

is_managed_endpoint() { awk -F'\t' -v e="$1" '$2 == e { found = 1 } END { exit !found }' "$managed_file"; }

recently_not_rex() {
  awk -F'\t' -v e="$1" -v now="$(date +%s)" -v ttl="$not_rex_ttl_seconds" \
    '$1 == e && now - $2 < ttl { found = 1 } END { exit !found }' "$not_rex_file"
}

# This Mac's own Rex server can be on the tailnet too; never add it as a remote host.
local_host_id="$(rex --autostart=false --timeout "$probe_timeout" whoami --json 2>/dev/null | jq -r '.host_id // empty' || true)"

# Probe online devices that are neither managed nor known not to be Rex, in parallel.
probe_index=0
while IFS=$'\t' read -r label endpoint online; do
  [ "$online" = "true" ] || continue
  is_managed_endpoint "$endpoint" && continue
  recently_not_rex "$endpoint" && continue
  probe_index=$((probe_index + 1))
  (
    probe_error="$work_dir/probe-error.$probe_index"
    if whoami="$(rex -S "$endpoint" --autostart=false --timeout "$probe_timeout" whoami --json 2>"$probe_error")" &&
      jq -e '.rex_version' >/dev/null 2>&1 <<<"$whoami"; then
      if [ -z "$local_host_id" ] || [ "$(jq -r '.host_id // empty' <<<"$whoami")" != "$local_host_id" ]; then
        printf '%s\t%s\n' "$label" "$endpoint" >"$work_dir/rex.$probe_index"
      fi
    # Cache only answers that prove the device isn't Rex: an HTTP error from a
    # non-Rex server, or nothing listening. A timeout or TLS failure can be a
    # new Rex node still waiting for its HTTPS certificate, so probe it again.
    elif grep -qE 'server returned [0-9]{3}|connection refused' "$probe_error"; then
      printf '%s\t%s\n' "$endpoint" "$(date +%s)" >"$work_dir/not-rex.$probe_index"
    fi
  ) &
done <"$work_dir/devices.tsv"
wait

cat "$work_dir"/rex.* 2>/dev/null >"$work_dir/new-rex.tsv" || true
if ls "$work_dir"/not-rex.* >/dev/null 2>&1; then
  awk -F'\t' -v now="$(date +%s)" -v ttl="$not_rex_ttl_seconds" 'now - $2 < ttl' "$not_rex_file" \
    | cat - "$work_dir"/not-rex.* | sort -u -t$'\t' -k1,1 >"$work_dir/not-rex.next"
  $dry_run || mv "$work_dir/not-rex.next" "$not_rex_file"
fi

hosts_json="$(rex hosts list --json)"

host_endpoints_for() {
  jq -r --arg label "$(lower "$1")" \
    '.hosts[].host | select((.label | ascii_downcase) == $label) | .endpoints | join(" ")' \
    <<<"$hosts_json"
}

# The Rex app stores endpoints without the scheme, so compare them without it.
host_label_at_endpoint() {
  jq -r --arg e "${1#https://}" \
    'first(.hosts[].host | select(any(.endpoints[]; ltrimstr("https://") == $e)) | .label) // empty' \
    <<<"$hosts_json"
}

record_managed() {
  $dry_run && return
  printf '%s\t%s\n' "$1" "$2" >>"$managed_file"
}

while IFS=$'\t' read -r label endpoint; do
  [ -n "$label" ] || continue
  existing="$(host_endpoints_for "$label")"
  listed_as="$(host_label_at_endpoint "$endpoint")"
  if [ -n "$listed_as" ] && [ "$(lower "$listed_as")" != "$(lower "$label")" ]; then
    continue
  elif [ -z "$existing" ]; then
    run rex hosts add "$label" "$endpoint" --icon server
    record_managed "$label" "$endpoint"
  elif [ "$existing" = "$endpoint" ]; then
    record_managed "$label" "$endpoint"
  else
    echo "sync-ona-hosts: a host called $label already exists at $existing, skipping $endpoint" >&2
  fi
done <"$work_dir/new-rex.tsv"
hosts_json="$(rex hosts list --json)"

device_state() {
  awk -F'\t' -v e="$1" '$2 == e { print ($3 == "true" ? "online" : "offline"); found = 1 }
    END { if (!found) print "gone" }' "$work_dir/devices.tsv"
}

: >"$work_dir/managed.next"
while IFS=$'\t' read -r label endpoint; do
  [ -n "$label" ] || continue
  state="$(device_state "$endpoint")"
  if [ -z "$(host_endpoints_for "$label")" ] && ! $dry_run; then
    continue
  elif [ "$state" = "gone" ] || { [ "$state" = "offline" ] && $prune_offline; }; then
    run rex hosts remove "$label"
  else
    printf '%s\t%s\n' "$label" "$endpoint" >>"$work_dir/managed.next"
  fi
done < <(sort -u "$managed_file")
$dry_run || mv "$work_dir/managed.next" "$managed_file"
