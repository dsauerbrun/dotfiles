#!/bin/bash
# Registers the integrations from the Guru card "MCP Servers for AI Assistants or Agents"
# (https://app.getguru.com/card/iRrEK44T) at user level in pi, Codex, and Claude Code.
#
# The configs and OAuth tokens these write already live on EFS (see post-start-install.sh),
# so on an existing volume this is a no-op. It only adds missing entries and never replaces
# one, so edits made through each client's own UI survive.
#
# Server names match the obsidian project configs (.mcp.json, .codex/config.toml,
# .pi/mcp.json) so the project entry overrides the user entry instead of duplicating it.
#
# Atlassian MCP is added to pi and Codex only: Claude Code already gets the same v2 endpoint
# from the claude.ai organization connector.
#
# Left out on purpose:
# - Datadog MCP: replaced by the pup CLI (tokens persist via ~/.config/pup on EFS).
# - Guru MCP: deprecated in favor of Glean.
# - context7: not wanted (obsidian's project configs still define it).
# - unix-timestamps-mcp: unreviewed single-author GitHub repo; mcp-datetime covers the need.
set -uo pipefail
# Commands are word-split from strings; disable globbing so "?" in the Mongo URI stays literal.
set -f
export PATH="/usr/local/share/nvm/current/bin:$HOME/.local/bin:$PATH"

GLEAN_URL="https://vanta-be.glean.com/mcp/default"
# v2 publishes OAuth protected-resource metadata and supports client ID metadata
# documents; v1/sse is the endpoint the Guru card shows, which Atlassian has superseded.
ATLASSIAN_URL="https://mcp.atlassian.com/v2/mcp"
MONGO_URI="mongodb://localhost:27017/?directConnection=true"

# npx run from inside the obsidian pnpm workspace takes ~35s to start, past Claude's 30s
# MCP startup timeout; resolving from $HOME takes ~1s.
NPX="npx --prefix $HOME -y"

# name|command and args (space separated, no spaces inside an argument)
STDIO_SERVERS=(
  "eslint|$NPX @eslint/mcp@0.3.17"
  "datetime|$NPX @odgrim/mcp-datetime@0.2.0"
  "langsmith|uvx langsmith-mcp-server@0.1.1"
  "mongodb-local|$NPX mongodb-mcp-server@3.4.0 --readOnly"
)

# Environment each server needs, as KEY=VALUE. ${NAME} values are read from the
# environment at server start (Ona secrets), never written to config files.
# Optional Ona secrets a server reads when present. pi and Claude pass their whole
# environment to stdio servers, so only Codex needs these listed (as env_vars).
# LANGSMITH_WORKSPACE_ID: the API key is organization-scoped, so project and run calls
# return 403 without a workspace.
codex_optional_env() {
  case $1 in
    langsmith) echo LANGSMITH_WORKSPACE_ID ;;
  esac
}

server_env() {
  case $1 in
    langsmith) echo 'LANGSMITH_API_KEY=${LANGSMITH_API_KEY}' ;;
    # Local dev database only. Never point this at staging or production: the card forbids
    # connecting AI tools to systems that hold customer data.
    mongodb-local) echo "MDB_MCP_CONNECTION_STRING=$MONGO_URI MDB_MCP_TELEMETRY=disabled" ;;
  esac
}

json_has_server() {
  python3 - "$1" "$2" <<'EOF'
import json, sys
try:
    servers = json.load(open(sys.argv[1])).get("mcpServers", {})
except FileNotFoundError:
    servers = {}
sys.exit(0 if sys.argv[2] in servers else 1)
EOF
}

setup_pi() {
  command -v pi >/dev/null || { echo "pi not installed; skipping" >&2; return; }
  local cfg="$HOME/.pi/agent/mcp.json"
  json_has_server "$cfg" glean_default || pi mcp add glean_default --url "$GLEAN_URL"
  json_has_server "$cfg" atlassian || pi mcp add atlassian --url "$ATLASSIAN_URL"
  local entry name cmd env_args kv
  for entry in "${STDIO_SERVERS[@]}"; do
    name=${entry%%|*} cmd=${entry#*|}
    json_has_server "$cfg" "$name" && continue
    env_args=()
    for kv in $(server_env "$name"); do env_args+=(--env "$kv"); done
    # shellcheck disable=SC2086
    pi mcp add "$name" "${env_args[@]}" -- $cmd
  done
}

setup_claude() {
  command -v claude >/dev/null || { echo "claude not installed; skipping" >&2; return; }
  local cfg="$HOME/.claude.json"
  json_has_server "$cfg" glean_default ||
    claude mcp add --transport http --scope user glean_default "$GLEAN_URL"
  local entry name cmd env_args kv
  for entry in "${STDIO_SERVERS[@]}"; do
    name=${entry%%|*} cmd=${entry#*|}
    # obsidian's .mcp.json already defines these, and Claude flags a user entry with the
    # same name but a different command as a scope conflict.
    case $name in eslint | datetime) continue ;; esac
    json_has_server "$cfg" "$name" && continue
    env_args=()
    # Claude passes its own environment to stdio servers, so secrets need no entry.
    for kv in $(server_env "$name"); do [[ $kv == *'${'* ]] || env_args+=(-e "$kv"); done
    # shellcheck disable=SC2086
    claude mcp add --scope user "$name" "${env_args[@]}" -- $cmd
  done

  # Pre-approve the obsidian project servers so Claude doesn't prompt on each new
  # environment; the approval is stored in ~/.claude.json on EFS. Guru is deprecated and
  # context7 is not wanted.
  python3 - "$cfg" <<'EOF'
import json, sys
path = sys.argv[1]
data = json.load(open(path))
project = data.setdefault("projects", {}).setdefault("/workspaces/obsidian", {})
enabled = project.setdefault("enabledMcpjsonServers", [])
disabled = project.setdefault("disabledMcpjsonServers", [])
changed = False
for name in ["ESLint", "datetime", "chrome-devtools"]:
    if name not in enabled and name not in disabled:
        enabled.append(name); changed = True
for name in ["guru", "context7"]:
    if name not in enabled and name not in disabled:
        disabled.append(name); changed = True
if changed:
    # Write in place: ~/.claude.json is a symlink to EFS and must stay one.
    with open(path, "r+") as f:
        f.seek(0); json.dump(data, f, indent=2); f.truncate()
EOF
}

setup_codex() {
  command -v codex >/dev/null || { echo "codex not installed; skipping" >&2; return; }
  local cfg="$HOME/.codex/config.toml"
  touch "$cfg"
  # Keep MCP OAuth tokens in ~/.codex/.credentials.json (EFS), not an OS keyring that
  # disappears with the machine. Top-level keys must precede the first table.
  if ! grep -q '^mcp_oauth_credentials_store' "$cfg"; then
    { echo 'mcp_oauth_credentials_store = "file"'; cat "$cfg"; } >"$cfg.tmp" &&
      cat "$cfg.tmp" >"$cfg" && rm -f "$cfg.tmp"
  fi
  grep -q '^\[mcp_servers\.glean_default\]' "$cfg" ||
    printf '\n[mcp_servers.glean_default]\nurl = "%s"\n' "$GLEAN_URL" >>"$cfg"
  grep -q '^\[mcp_servers\.atlassian\]' "$cfg" ||
    printf '\n[mcp_servers.atlassian]\nurl = "%s"\n' "$ATLASSIAN_URL" >>"$cfg"
  # Codex merges this into obsidian's project context7 entry, turning it off.
  grep -q '^\[mcp_servers\.context7\]' "$cfg" ||
    printf '\n[mcp_servers.context7]\nenabled = false\n' >>"$cfg"
  local entry name cmd prog args kv env_vars env_literal
  for entry in "${STDIO_SERVERS[@]}"; do
    name=${entry%%|*} cmd=${entry#*|}
    grep -q "^\[mcp_servers\.$name\]" "$cfg" && continue
    read -r prog args <<<"$cmd"
    env_vars=() env_literal=()
    for kv in $(server_env "$name"); do
      # Codex starts servers with a minimal environment; env_vars forwards named variables.
      if [[ $kv == *'${'* ]]; then env_vars+=("\"${kv%%=*}\""); else env_literal+=("${kv%%=*} = \"${kv#*=}\""); fi
    done
    for kv in $(codex_optional_env "$name"); do env_vars+=("\"$kv\""); done
    {
      printf '\n[mcp_servers.%s]\ncommand = "%s"\n' "$name" "$prog"
      printf 'args = [%s]\n' "$(printf '"%s", ' $args | sed 's/, $//')"
      printf 'startup_timeout_sec = 60\n'
      [ ${#env_vars[@]} -gt 0 ] && printf 'env_vars = [%s]\n' "$(IFS=,; echo "${env_vars[*]}")"
      if [ ${#env_literal[@]} -gt 0 ]; then
        printf '\n[mcp_servers.%s.env]\n' "$name"
        printf '%s\n' "${env_literal[@]}"
      fi
    } >>"$cfg"
  done
}

# Statsig CLI from the card. It reads its keys only from the statsig.com entry in ~/.netrc,
# so write them there from the STATSIG_* Ona secrets on every start.
setup_siggy() {
  command -v siggy >/dev/null || npm install -g --ignore-scripts @statsig/siggy@0.0.4 || return
  if [ -z "${STATSIG_CLIENT_API_KEY:-}" ] || [ -z "${STATSIG_CONSOLE_API_KEY:-}" ]; then
    echo "STATSIG_CLIENT_API_KEY or STATSIG_CONSOLE_API_KEY unset; skipping siggy config" >&2
    return
  fi
  # siggy rewrites ~/.netrc with default permissions; an existing file keeps its mode.
  (umask 077 && touch "$HOME/.netrc") && chmod 600 "$HOME/.netrc"
  siggy config -k "$STATSIG_CLIENT_API_KEY" -c "$STATSIG_CONSOLE_API_KEY" >/dev/null
}

# Google Workspace CLI from the Guru card "CLI Tools for Agents"
# (https://app.getguru.com/card/iGokqkBT): how agents edit Google Docs. Its OAuth client
# (~/.config/gws/client_secret.json) and credentials live on EFS, and .zshrc selects the
# file keyring backend so the credential key does too. The npm package fetches the binary
# on first run, so run it once here rather than inside an agent's sandbox.
setup_gws() {
  command -v gws >/dev/null || npm install -g --ignore-scripts @googleworkspace/cli@0.22.5 || return
  gws --version >/dev/null
  [ -f "$HOME/.config/gws/client_secret.json" ] ||
    echo "gws: ~/.config/gws/client_secret.json missing; copy it from the Guru card" >&2
}

setup_siggy
setup_gws

setup_pi
setup_claude
setup_codex
