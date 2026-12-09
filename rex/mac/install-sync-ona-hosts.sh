#!/bin/bash
# Runs on the Mac. Installs a launchd agent that runs sync-ona-hosts.sh every
# minute and at login. Rerun after moving the dotfiles checkout.
set -euo pipefail

label="com.dotfiles.rex-sync-ona-hosts"
script="$(cd "$(dirname "$0")" && pwd)/sync-ona-hosts.sh"
plist="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/rex-sync-ona-hosts.log"

chmod +x "$script"
mkdir -p "$(dirname "$plist")" "$(dirname "$log")"

cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$script</string>
  </array>
  <key>StartInterval</key><integer>60</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Installed $label; logs at $log"
