#!/bin/sh
# Installs the local server as a macOS LaunchAgent: starts at login, restarts if it crashes.
set -eu

LABEL="com.claude-dictionary.server"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/claude-dictionary.log"
NODE="$(command -v node || true)"

[ -n "$NODE" ] || { echo "node not found on PATH (need Node 20.6+)"; exit 1; }
[ -f "$ROOT/.env" ] || { echo "Missing $ROOT/.env — copy .env.example and add your API key"; exit 1; }

(cd "$ROOT/server" && npm install --omit=dev --silent)

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$NODE</string>
    <string>--max-old-space-size=64</string>
    <string>--env-file=$ROOT/.env</string>
    <string>$ROOT/server/server.js</string>
  </array>
  <key>WorkingDirectory</key><string>$ROOT/server</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed. Server runs at login on http://127.0.0.1:8787 (log: $LOG)"
