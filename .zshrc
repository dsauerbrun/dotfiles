export PATH="$HOME/.opencode/bin:$PATH"

# Ona writes most secrets only to this file, which bash sources from .bashrc and
# /etc/profile but zsh never reads. Agents started from zsh (pi, Codex, Claude)
# pass this environment to their MCP servers.
[ -f /etc/profile.d/ona-secrets.sh ] && . /etc/profile.d/ona-secrets.sh

# gws (Google Workspace CLI): keep the credential encryption key in ~/.config/gws
# (on EFS) instead of an OS keyring that doesn't survive the machine. The project ID
# comes from the OAuth client file so the work value stays out of this public repo.
export GOOGLE_WORKSPACE_CLI_KEYRING_BACKEND=file
if [ -r ~/.config/gws/client_secret.json ] && (( $+commands[jq] )); then
  export GOOGLE_WORKSPACE_PROJECT_ID=$(jq -r '.installed.project_id // empty' ~/.config/gws/client_secret.json)
fi

export ZSH="${HOME}/.oh-my-zsh"

# theme
ZSH_THEME="apple"

# aliases
source $ZSH/oh-my-zsh.sh
source $HOME/.aliases

TERM=xterm-256color

# rex: rex-setup.sh is the one place that knows how the server starts (with
# --tailscale and this workspace's node name). A bare "rex server start" typed
# by hand goes through it, so it can't come up as Tailscale's default "rex".
# Anything else passes straight through.
rex() {
  if [[ $# -eq 2 && "$1" == server && "$2" == start && -x "$HOME/dotfiles/rex-setup.sh" ]]; then
    "$HOME/dotfiles/rex-setup.sh"
  else
    command rex "$@"
  fi
}

# rex on SSH login: start the server if none is running. Otherwise print the
# tailnet URL so it can be copied, or the Tailscale sign-in link when the
# server still needs one.
# The dotfiles post-start hook also starts the server, but it runs after the
# rest of the workspace setup, which can take minutes after a power-on. Logging
# in first starts it the same way, and the hook's later start is a no-op.
# --autostart=false keeps a status check from launching a server without --tailscale.
if [[ -n "$SSH_CONNECTION" ]] && (( $+commands[rex] )); then
  if rex_status=$(command rex server status --autostart=false --timeout 2s 2>/dev/null); then
    # The https line reads "pending" until the certificate is issued, so only
    # an actual URL counts.
    rex_url=$(print -r -- "$rex_status" | sed -n 's|^  https: \(https://.*\)|\1|p')
    rex_login_url=$(print -r -- "$rex_status" | sed -n 's/^  authenticate: //p')
    if [[ -n "$rex_login_url" ]]; then
      echo "rex: Tailscale sign-in needed: $rex_login_url"
    elif [[ -n "$rex_url" ]]; then
      echo "rex tailnet url:"
      echo "$rex_url"
    else
      echo "rex: server running, tailnet https not ready yet (check rex-status)"
    fi
  elif [[ -x "$HOME/dotfiles/rex-setup.sh" ]]; then
    echo "rex: no server running, starting one"
    "$HOME/dotfiles/rex-setup.sh"
  fi
  unset rex_status rex_url rex_login_url
fi

# rex sessions: the Mac app creates sessions without a working directory, so
# their shells start in $HOME. Start in the workspace instead. Splits and tabs
# that inherit a pane's directory are already elsewhere and are left alone.
if [[ "$TERM_PROGRAM" == rex && "$PWD" == "$HOME" && -d /workspaces/obsidian ]]; then
  cd /workspaces/obsidian
fi

# rexurrect (see rexurrect/README.md): record each Rex block's last command.
[[ -r ~/.zsh/rexurrect.plugin.zsh ]] && source ~/.zsh/rexurrect.plugin.zsh
