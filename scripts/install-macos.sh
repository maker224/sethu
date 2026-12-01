#!/usr/bin/env bash
# Copy the local Sethu.app into /Applications and clear the quarantine flag
# so Gatekeeper does not block the unsigned build.
set -euo pipefail

APP="${1:-/Volumes/mydisk/sethu/build/macos/Sethu.app}"
DEST="/Applications/Sethu.app"

if [ ! -d "$APP" ]; then
  echo "App bundle not found: $APP" >&2
  exit 1
fi

rm -rf "$DEST"
cp -R "$APP" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
echo "Installed $DEST"
open "$DEST"
