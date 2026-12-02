#!/bin/bash
# Installs Sethu.app into /Applications and clears the macOS quarantine
# flag so Gatekeeper does not warn about the ad-hoc signed build.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_APP="$SRC_DIR/Sethu.app"
DEST="/Applications/Sethu.app"

if [ ! -d "$SRC_APP" ]; then
  echo "Sethu.app not found next to this script." >&2
  exit 1
fi

echo "Installing Sethu…"
# Quit a running copy first so we never replace files out from under it.
osascript -e 'tell application "Sethu" to quit' >/dev/null 2>&1 || true
pkill -x Sethu 2>/dev/null || true
sleep 1

rm -rf "$DEST"
cp -R "$SRC_APP" "$DEST"

# The downloaded image carries macOS's quarantine flag; strip it everywhere
# it may have landed. This is what stops the "could not be verified" warning.
sudo xattr -dr com.apple.quarantine "$DEST" 2>/dev/null ||
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null ||
  true
xattr -d com.apple.quarantine "$DEST/Contents/MacOS/Sethu" 2>/dev/null || true

echo "Sethu installed to /Applications."
open "$DEST"

# If macOS still throws the malware warning, the flag could not be cleared
# (e.g. the copy is in a managed folder). Tell the user the two real outs.
cat <<'HINT'

────────────────────────────────────────────────────────
If macOS still says "Apple could not verify Sethu":
  1. Open  System Settings → Privacy & Security
  2. Scroll to "Sethu was blocked from use…" → click  Open Anyway
  3. Click  Open  (enter your password if asked)

Or in Terminal:
  xattr -dr com.apple.quarantine /Applications/Sethu.app

This warning appears because the build is signed ad-hoc, not
notarized with an Apple Developer ID.
────────────────────────────────────────────────────────
HINT
