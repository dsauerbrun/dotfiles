#!/usr/bin/env bash
# Runs on the Mac. Starts all of your unarchived Ona environments, makes sure
# each one's rex server is up, and prints its tailnet URL or the Tailscale
# sign-in link. See README.md in this directory. Works with macOS bash 3.2.
#
# Usage:
#   ona-start-all             # start envs, then report rex status for each
#   ona-start-all --dont-wait # kick off starts and return immediately (no rex check)
#   ona-start-all --no-rex    # start envs but skip the rex check
#   ona-start-all --rex-only  # don't start anything, just report rex for running envs
#   ona-start-all --dry-run   # just show what would be started
#
# Any other flags are passed through to `ona environments start`.
set -euo pipefail

command -v jq >/dev/null || { echo "jq is required (brew install jq)" >&2; exit 1; }

dry_run=false check_rex=true do_start=true
start_args=()
for arg in "$@"; do
  case "$arg" in
    --dry-run|-n) dry_run=true ;;
    --no-rex)     check_rex=false ;;
    --rex-only)   do_start=false ;;
    --dont-wait)  check_rex=false; start_args+=("$arg") ;;
    *)            start_args+=("$arg") ;;
  esac
done

REX_POLL_SECONDS=${REX_POLL_SECONDS:-180}   # how long to wait for rex per env

# --- Remote snippet ---------------------------------------------------------
# Mirrors the SSH-login block in your dotfiles' .zshrc: if no rex server is
# running, launch ~/dotfiles/rex-setup.sh detached (it can take longer than an
# `ona exec` call is allowed to run), then report the tailscale state as one of:
#   LOGIN <url> | URL <url> | PENDING | NOREX
read -r -d '' REMOTE <<'EOF' || true
if ! command -v rex >/dev/null 2>&1 && [ ! -x "$HOME/dotfiles/rex-setup.sh" ]; then
  echo NOREX; exit 0
fi
if ! rex server status --autostart=false --timeout 2s >/dev/null 2>&1; then
  if [ -x "$HOME/dotfiles/rex-setup.sh" ] && ! pgrep -f rex-setup.sh >/dev/null 2>&1; then
    setsid nohup "$HOME/dotfiles/rex-setup.sh" >/tmp/rex-setup.log 2>&1 </dev/null &
  fi
  echo PENDING; exit 0
fi
s=$(rex server status --autostart=false --timeout 2s 2>/dev/null)
login=$(printf '%s\n' "$s" | sed -n 's/^  authenticate: //p' | head -1)
url=$(printf '%s\n' "$s" | sed -n 's|^  https: \(https://.*\)|\1|p' | head -1)
if [ -n "$login" ]; then echo "LOGIN $login"
elif [ -n "$url" ]; then echo "URL $url"
else echo PENDING
fi
EOF
# `ona exec` joins its args into a single `sh -c` string, so ship the snippet
# base64-encoded to avoid any quoting/newline mangling.
REMOTE_CMD="echo $(printf '%s' "$REMOTE" | base64 | tr -d '\n') | base64 -d | bash -l"

rex_report() {  # $1 = env id, $2 = env name
  local id=$1 name=$2 deadline=$((SECONDS + REX_POLL_SECONDS)) out=""
  while :; do
    out=$(ona environments exec "$id" --timeout 30 -- "$REMOTE_CMD" 2>/dev/null | tail -1 || true)
    case "$out" in
      "LOGIN "*) echo "[$name] rex: Tailscale sign-in needed: ${out#LOGIN }"; return ;;
      "URL "*)   echo "[$name] rex tailnet url:"; echo "  ${out#URL }"; return ;;
      NOREX)     echo "[$name] rex: not installed in this environment"; return ;;
    esac
    if (( SECONDS >= deadline )); then
      echo "[$name] rex: not ready after ${REX_POLL_SECONDS}s (ssh in or run rex-status)"
      return
    fi
    sleep 5
  done
}

# --- Find environments ------------------------------------------------------
all=$(ona environments list -o json | jq -r '
  .[] | select(.metadata.archivedAt == null)
  | "\(.id)\t\(.metadata.name)\t\(.status.phase)"')

if [[ -z "$all" ]]; then
  echo "No unarchived environments."
  exit 0
fi

to_start=$(awk -F'\t' '$3 !~ /RUNNING|STARTING|CREATING|UPDATING|DELETING|DELETED/' <<<"$all")

if $do_start; then
  if [[ -z "$to_start" ]]; then
    echo "All unarchived environments are already running (or starting)."
  else
    echo "Starting:"
    cut -f2 <<<"$to_start" | sed 's/^/  - /'
    if ! $dry_run; then
      ids=()
      while IFS=$'\t' read -r id _ _; do ids+=("$id"); done <<<"$to_start"
      ona environments start "${ids[@]}" ${start_args[@]+"${start_args[@]}"}
    fi
  fi
fi

$dry_run && exit 0
$check_rex || exit 0

# --- Rex status for every running unarchived env (checked in parallel) -----
running=$(ona environments list -o json | jq -r '
  .[] | select(.metadata.archivedAt == null)
  | select(.status.phase == "ENVIRONMENT_PHASE_RUNNING")
  | "\(.id)\t\(.metadata.name)"')

if [[ -z "$running" ]]; then
  echo "No running environments to check rex on."
  exit 0
fi

echo
echo "Checking rex servers..."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
i=0
while IFS=$'\t' read -r id name; do
  rex_report "$id" "$name" >"$tmp/$i" &
  i=$((i + 1))
done <<<"$running"
wait

echo
for ((j = 0; j < i; j++)); do cat "$tmp/$j"; done
