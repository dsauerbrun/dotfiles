#!/bin/bash
# Runs on the Mac. Mirrors the Rex servers that rex-setup.sh puts on the tailnet
# (<owner>-<ona env>-rex) into `rex hosts`, so new Ona workspaces show up in the
# Rex client without File > Add Remote Host.
#
# A host is managed by this script when its only endpoint is
# https://<owner>-*-rex*.<tailnet>; other hosts are never touched.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: sync-ona-hosts.sh [--dry-run] [--prune-offline] [--status-file FILE]

  --dry-run         print the rex hosts commands instead of running them
  --prune-offline   also remove hosts whose node is on the tailnet but offline
                    (stopped Ona workspaces); by default only nodes that left
                    the tailnet are removed
  --status-file     read `tailscale status --json` output from FILE

REX_ONA_OWNER overrides the node-name prefix (default: first initial + last
name from your Tailscale login, e.g. dsauerbrun).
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

status_json="$(tailscale_status)"

if [ "$(jq -r '.BackendState' <<<"$status_json")" != "Running" ]; then
  echo "sync-ona-hosts: Tailscale is not running on this Mac, skipping" >&2
  exit 0
fi

# Matches default_hostname in rex-setup.sh: first.last@ -> flast.
owner="${REX_ONA_OWNER:-$(jq -r '
  (.User[(.Self.UserID | tostring)].LoginName // "") | split("@")[0]
  | if test("\\.") then (.[0:1] + (split(".") | last)) else . end
  | ascii_downcase' <<<"$status_json")}"
[ -n "$owner" ] || { echo "sync-ona-hosts: could not determine owner" >&2; exit 1; }

# One line per Rex node I own: label, https endpoint, online.
# Tailscale appends -N when a name collides, so <owner>-<env>-rex-2 is accepted.
peers="$(jq -r --arg owner "$owner" '
  .Self.UserID as $me
  | .Peer // {} | to_entries[] | .value
  | select(.UserID == $me)
  | (.DNSName | rtrimstr(".")) as $dns
  | ($dns | split(".")[0]) as $node
  | ($node | capture("^\($owner)-(?<env>.+)-rex(-[0-9]+)?$")) as $m
  | [$m.env, "https://\($dns)", (.Online | tostring)] | @tsv
' <<<"$status_json")"

hosts_json="$(rex hosts list --json)"
tailnet_suffix="$(jq -r '.MagicDNSSuffix' <<<"$status_json")"

managed="$(jq -r --arg owner "$owner" --arg suffix "$tailnet_suffix" '
  .hosts[].host
  | select((.endpoints | length) == 1)
  | select(.endpoints[0] | test("^https://\($owner)-.+-rex(-[0-9]+)?\\.\($suffix | gsub("\\."; "\\."))$"))
  | [.label, .endpoints[0]] | @tsv
' <<<"$hosts_json")"

label_in_use() {
  jq -e --arg label "$1" \
    'any(.hosts[].host; (.label | ascii_downcase) == ($label | ascii_downcase))' \
    <<<"$hosts_json" >/dev/null
}

managed_endpoint_for() {
  awk -F'\t' -v l="$1" 'tolower($1) == tolower(l) { print $2 }' <<<"$managed"
}

wanted_labels=""
while IFS=$'\t' read -r label endpoint online; do
  [ -n "$label" ] || continue
  if [ "$online" != "true" ] && $prune_offline; then
    continue
  fi
  wanted_labels+="$(tr "[:upper:]" "[:lower:]" <<<"$label")"$'\n'
  current="$(managed_endpoint_for "$label")"
  if [ "$current" = "$endpoint" ]; then
    continue
  elif [ -n "$current" ]; then
    run rex hosts edit "$label" --endpoint "$endpoint"
  elif label_in_use "$label"; then
    echo "sync-ona-hosts: a host you added by hand is already called $label, skipping $endpoint" >&2
  else
    run rex hosts add "$label" "$endpoint" --icon server
  fi
done <<<"$peers"

while IFS=$'\t' read -r label _endpoint; do
  [ -n "$label" ] || continue
  grep -qxF "$(tr "[:upper:]" "[:lower:]" <<<"$label")" <<<"$wanted_labels" || run rex hosts remove "$label"
done <<<"$managed"
