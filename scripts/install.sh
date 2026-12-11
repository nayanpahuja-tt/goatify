#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

skip_soloist=${GOATIFY_NO_SOLOIST:-}
[ "${1:-}" = "--no-soloist" ] && skip_soloist=1

domain="gui/$(id -u)"
agents="$HOME/Library/LaunchAgents"
app="build/Goatify.app"
dest="$HOME/Applications/Goatify.app"

bootstrap() {
  label=$1
  plist="$agents/$label.plist"
  launchctl bootout "$domain/$label" 2>/dev/null || true
  # launchd answers "5: Input/output error" when bootstrap follows bootout too quickly.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    launchctl bootstrap "$domain" "$plist" 2>/dev/null && return 0
    sleep 0.5
  done
  launchctl bootstrap "$domain" "$plist"
}

[ -d "$app" ] || scripts/build.sh
mkdir -p "$HOME/Applications" "$agents" "$HOME/Library/Logs"

if [ -z "$skip_soloist" ]; then
  soloist=$(command -v soloist || echo /opt/homebrew/bin/soloist)
  if [ ! -x "$soloist" ]; then
    echo "Soloist not found. Install it with: brew install --cask spotify-soloist" >&2
    exit 1
  fi
  log="$HOME/Library/Logs/soloist.log"
  plist="$agents/dev.goatify.soloist.plist"
  new=$(mktemp)
  cat > "$new" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>dev.goatify.soloist</string>
  <key>ProgramArguments</key>
  <array>
    <string>$soloist</string>
    <string>-n</string><string>Mac</string>
    <string>-w</string><string>127.0.0.1:0</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>Crashed</key><true/></dict>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
PLIST
  if cmp -s "$new" "$plist" && launchctl print "$domain/dev.goatify.soloist" >/dev/null 2>&1; then
    rm "$new"
  else
    chmod 644 "$new"
    mv "$new" "$plist"
    bootstrap dev.goatify.soloist
  fi
  echo "Soloist runs as launchd agent dev.goatify.soloist (log: $log)."
fi

launchctl bootout "$domain/dev.goatify.app" 2>/dev/null || true
rm -rf "$dest"
ditto "$app" "$dest"
cat > "$agents/dev.goatify.app.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>dev.goatify.app</string>
  <key>ProgramArguments</key>
  <array><string>$dest/Contents/MacOS/Goatify</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
bootstrap dev.goatify.app
echo "Installed $dest as launchd agent dev.goatify.app. It starts at login and restarts after a crash; Quit keeps it closed."
