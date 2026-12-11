#!/bin/sh
set -eu
domain="gui/$(id -u)"
for label in dev.goatify.app dev.goatify.soloist; do
  launchctl bootout "$domain/$label" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$label.plist"
done
rm -rf "$HOME/Applications/Goatify.app"
if [ "${1:-}" = "--purge" ]; then
  rm -rf "$HOME/Library/Application Support/Goatify" "$HOME/Library/Caches/dev.goatify.app"
  defaults delete dev.goatify.app 2>/dev/null || true
  echo "Removed Goatify, its launchd agents, sign-in, settings and art cache."
else
  echo "Removed Goatify and its launchd agents. Sign-in and settings are kept; rerun with --purge to delete them."
fi
