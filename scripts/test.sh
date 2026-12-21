#!/usr/bin/env bash
# Generate the Xcode project and run the unit tests.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
xcodebuild \
  -project Sethu.xcodeproj \
  -scheme Sethu \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED="${CODE_SIGNING_ALLOWED:-YES}" \
  test
