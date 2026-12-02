#!/bin/bash
# Copies Sethu.app into /Applications and clears the macOS quarantine flag
# so Gatekeeper stops warning about the ad-hoc signed build.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)/Sethu.app"
DEST="/Applications/Sethu.app"

if [ ! -d "$APP_DIR" ]; then
  echo "Sethu.app not found next to this script." >&2
  exit 1
fi

rm -rf "$DEST"
cp -R "$APP_DIR" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "Sethu installed to /Applications."
open "$DEST"
