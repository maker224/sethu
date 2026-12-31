#!/usr/bin/env bash
# Build a Release app, package a drag-to-Applications DMG and write checksums.
#
# Usage: scripts/package-release.sh [version]
#
# Optional environment:
#   SIGN_IDENTITY      Developer ID Application identity (if present, signs app + DMG)
#   TEAM_ID            Apple Developer team ID (used with SIGN_IDENTITY)
#   NOTARY_PROFILE     xcrun notarytool keychain profile (if set with signing, notarizes + staples)
#   DIST_DIR           Output directory (default: dist)
#   BUILD_DIR          Intermediate build directory (default: temporary directory)
#
# Without SIGN_IDENTITY the app is ad-hoc signed for local execution and the DMG
# is clearly labelled "-unsigned" (not Developer ID signed / not notarized).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

python3 "$ROOT/scripts/sync_version.py" --check >/dev/null
PROJECT_VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/version.json")"
PROJECT_BUILD_NUMBER="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["buildNumber"])' "$ROOT/version.json")"
if [ -z "$PROJECT_VERSION" ] || [ -z "$PROJECT_BUILD_NUMBER" ]; then
    echo "Could not determine version/build from version.json" >&2
    exit 2
fi
VERSION="${1:-$PROJECT_VERSION}"
if [ "$VERSION" != "$PROJECT_VERSION" ]; then
    echo "Version mismatch: requested $VERSION but version.json is $PROJECT_VERSION." >&2
    echo "Run ./scripts/bump-version.sh $VERSION first so downloadables get a consistent new version/build." >&2
    exit 2
fi

DIST_DIR="${DIST_DIR:-$ROOT/dist}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
TEAM_ID="${TEAM_ID:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
mkdir -p "$DIST_DIR"

CLEANUP_BUILD=0
if [ -z "${BUILD_DIR:-}" ]; then
    BUILD_DIR="$(mktemp -d /tmp/kdc-release.XXXXXX)"
    CLEANUP_BUILD=1
else
    mkdir -p "$BUILD_DIR"
fi
cleanup() {
    if [ "$CLEANUP_BUILD" -eq 1 ]; then
        rm -rf "$BUILD_DIR"
    fi
}
trap cleanup EXIT

IS_SIGNED=0
if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
    if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_IDENTITY"; then
        IS_SIGNED=1
    else
        echo "Warning: signing identity '$SIGN_IDENTITY' not found in keychain; building unsigned." >&2
    fi
fi

echo "==> Generating project (version $VERSION build $PROJECT_BUILD_NUMBER)"
FINGERPRINT="$(python3 "$ROOT/scripts/release_metadata.py" fingerprint)"
echo "    Source fingerprint $FINGERPRINT"
xcodegen generate >/dev/null

echo "==> Building Release app"
BUILD_ARGS=(
    -project Sethu.xcodeproj
    -scheme Sethu
    -configuration Release
    -destination 'platform=macOS'
    -derivedDataPath "$BUILD_DIR/DerivedData"
    MARKETING_VERSION="$VERSION"
    CURRENT_PROJECT_VERSION="$PROJECT_BUILD_NUMBER"
    SETHU_BUILD_FINGERPRINT="$FINGERPRINT"
    ARCHS="arm64 x86_64"
    ONLY_ACTIVE_ARCH=NO
)
if [ "$IS_SIGNED" -eq 1 ]; then
    xcodebuild "${BUILD_ARGS[@]}" \
        CODE_SIGN_STYLE=Manual \
        CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
        DEVELOPMENT_TEAM="$TEAM_ID" \
        CODE_SIGNING_ALLOWED=YES \
        OTHER_CODE_SIGN_FLAGS="--options runtime --timestamp" \
        build
else
    xcodebuild "${BUILD_ARGS[@]}" CODE_SIGNING_ALLOWED=NO build
fi

APP="$BUILD_DIR/DerivedData/Build/Products/Release/Sethu.app"
if [ ! -d "$APP" ]; then
    echo "Release app not found at $APP" >&2
    exit 1
fi

BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILT_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
if [ "$BUILT_VERSION" != "$VERSION" ]; then
    echo "Version mismatch: expected $VERSION, built $BUILT_VERSION" >&2
    exit 1
fi
if [ "$BUILT_BUILD" != "$PROJECT_BUILD_NUMBER" ]; then
    echo "Build mismatch: expected $PROJECT_BUILD_NUMBER, built $BUILT_BUILD" >&2
    exit 1
fi
BUILT_FINGERPRINT="$(/usr/libexec/PlistBuddy -c 'Print :SethuBuildFingerprint' "$APP/Contents/Info.plist" 2>/dev/null || true)"
if [ "$BUILT_FINGERPRINT" != "$FINGERPRINT" ]; then
    echo "Fingerprint mismatch: expected $FINGERPRINT, built $BUILT_FINGERPRINT" >&2
    exit 1
fi
echo "    Built Sethu $BUILT_VERSION ($BUILT_BUILD), fingerprint $BUILT_FINGERPRINT"
ARCHS_BUILT="$(/usr/bin/lipo -archs "$APP/Contents/MacOS/Sethu" 2>/dev/null || true)"
if ! printf '%s\n' "$ARCHS_BUILT" | grep -qw arm64 || ! printf '%s\n' "$ARCHS_BUILT" | grep -qw x86_64; then
    echo "Universal build check failed: expected arm64 + x86_64, got '$ARCHS_BUILT'" >&2
    exit 1
fi
echo "    Universal binary architectures: $ARCHS_BUILT"

if [ "$IS_SIGNED" -eq 1 ]; then
    echo "==> Signing app with '$SIGN_IDENTITY' (hardened runtime + entitlements)"
    codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime \
        --entitlements Resources/Sethu.entitlements "$APP"
    codesign --verify --deep --strict --verbose=2 "$APP"
else
    echo "==> Ad-hoc signing app for local execution (unsigned distribution build)"
    codesign --force --sign - --entitlements Resources/Sethu.entitlements "$APP"
    codesign --verify --deep --strict --verbose=2 "$APP"
fi

LABEL=""
if [ "$IS_SIGNED" -eq 1 ] && [ -n "$NOTARY_PROFILE" ]; then
    LABEL=""
elif [ "$IS_SIGNED" -eq 1 ]; then
    LABEL="-signed-not-notarized"
else
    LABEL="-unsigned"
fi

# Updater archive: zip containing Sethu.app. When notarizing, submit the zip,
# staple the app, then rebuild the zip so it carries the stapled ticket.
ZIP_NAME="Sethu-${VERSION}-universal${LABEL}.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
PRE_ZIP="$BUILD_DIR/Sethu-pre-notary.zip"
echo "==> Creating updater archive $ZIP_NAME"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$PRE_ZIP"
if [ "$IS_SIGNED" -eq 1 ] && [ -n "$NOTARY_PROFILE" ]; then
    echo "==> Notarizing app archive (profile: $NOTARY_PROFILE)"
    xcrun notarytool submit "$PRE_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    echo "==> Stapling notarization ticket to Sethu.app"
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    rm -f "$ZIP_PATH"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP_PATH"
elif [ "$IS_SIGNED" -eq 1 ]; then
    echo "    Notarization skipped (NOTARY_PROFILE not set)." >&2
    cp "$PRE_ZIP" "$ZIP_PATH"
else
    cp "$PRE_ZIP" "$ZIP_PATH"
fi

STAGING="$BUILD_DIR/dmg"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
if [ -n "$LABEL" ]; then
    printf '%s\n' \
        "Sethu $VERSION — UNSIGNED BUILD" \
        "" \
        "This DMG was built without a Developer ID Application certificate" \
        "and is not notarized by Apple. The app is ad-hoc signed so it can run" \
        "on the Mac that built it; macOS Gatekeeper will warn on other Macs." \
        "" \
        "To open on another Mac:" \
        "  1. Drag Sethu.app to Applications." \
        "  2. Right-click the app and choose Open, then confirm Open." \
        "  3. Or remove the quarantine attribute:" \
        "       xattr -dr com.apple.quarantine \"/Applications/Sethu.app\"" \
        "" \
        "See README.md for permissions (Local Network, Notifications, Accessibility)." \
        > "$STAGING/READ ME - UNSIGNED BUILD.txt"
fi

ARTIFACT_NAME="Sethu-${VERSION}-universal${LABEL}.dmg"
ARTIFACT_PATH="$DIST_DIR/$ARTIFACT_NAME"
echo "==> Creating DMG $ARTIFACT_NAME"
hdiutil create \
    -volname "Sethu $VERSION" \
    -srcfolder "$STAGING" \
    -ov -format UDZO \
    "$ARTIFACT_PATH" >/dev/null

if [ "$IS_SIGNED" -eq 1 ]; then
    codesign --force --sign "$SIGN_IDENTITY" --timestamp "$ARTIFACT_PATH"
    if [ -n "$NOTARY_PROFILE" ]; then
        echo "==> Notarizing DMG (profile: $NOTARY_PROFILE)"
        xcrun notarytool submit "$ARTIFACT_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$ARTIFACT_PATH"
        xcrun stapler validate "$ARTIFACT_PATH"
    else
        echo "    DMG notarization skipped (NOTARY_PROFILE not set)." >&2
    fi
fi

echo "==> Writing checksums"
(
    cd "$DIST_DIR"
    TMP_SUMS="$(mktemp "${TMPDIR:-/tmp}/sethu-macos-sums.XXXXXX")"
    if [ -f SHA256SUMS.txt ]; then
        grep -v -E "  ${ARTIFACT_NAME}$|  ${ZIP_NAME}$" SHA256SUMS.txt > "$TMP_SUMS" || true
    fi
    shasum -a 256 "$ARTIFACT_NAME" "$ZIP_NAME" >> "$TMP_SUMS"
    LC_ALL=C sort -k2 "$TMP_SUMS" -o "$TMP_SUMS"
    chmod 644 "$TMP_SUMS"
    mv "$TMP_SUMS" SHA256SUMS.txt
)
cat "$DIST_DIR/SHA256SUMS.txt"
METADATA_ARGS=(--platform macos --version "$VERSION" --build "$PROJECT_BUILD_NUMBER" --fingerprint "$FINGERPRINT" --dist "$DIST_DIR")
if [ "$DIST_DIR" = "$ROOT/dist" ]; then
    METADATA_ARGS+=(--notes "$ROOT/docs/release-notes.md")
fi
python3 "$ROOT/scripts/release_metadata.py" record "${METADATA_ARGS[@]}"
echo "==> Release artifact ready: $ARTIFACT_PATH"
