#!/bin/zsh
# Attiva (o riattiva) il rinnovo automatico ogni ora.
set -e
dir="$(cd "$(dirname "$0")/.." && pwd)"
plist="$HOME/Library/LaunchAgents/com.makerdash.autorefresh.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.makerdash.autorefresh</string>
  <key>ProgramArguments</key><array><string>/bin/zsh</string><string>$dir/scripts/auto_refresh.sh</string></array>
  <key>StartInterval</key><integer>3600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>/tmp/makerdash_autorefresh.out</string>
  <key>StandardErrorPath</key><string>/tmp/makerdash_autorefresh.err</string>
</dict>
</plist>
PL
launchctl bootout "gui/$(id -u)/com.makerdash.autorefresh" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Rinnovo automatico attivo ($plist)"
