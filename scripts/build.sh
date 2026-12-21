#!/usr/bin/env bash
# Generate the Xcode project and build the macOS app.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${CONFIGURATION:-Debug}"
xcodegen generate
xcodebuild \
  -project KDEConnectSwift.xcodeproj \
  -scheme KDEConnectSwift \
  -configuration "$CONFIGURATION" \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED="${CODE_SIGNING_ALLOWED:-YES}" \
  build
