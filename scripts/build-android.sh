#!/usr/bin/env bash
# Build the Sethu Android APK (Sethu protocol v8) and write its checksum.
#
# Usage: scripts/build-android.sh [version]
#
# Requires: JDK 17+ and Android SDK (platform android-35 + build-tools).
# Environment:
#   JAVA_HOME        JDK to use (auto-detected if unset)
#   ANDROID_HOME     Android SDK directory (or ANDROID_SDK_ROOT; defaults to
#                    ~/Library/Android/sdk on macOS)
#   DIST_DIR         Output directory (default: dist)
#
# The release APK is signed with a dedicated release keystore stored outside
# the repository (default: ~/.android/sethu-release.keystore, auto-created if
# missing). Override with SETHU_RELEASE_STORE_FILE / SETHU_RELEASE_STORE_PASSWORD
# / SETHU_RELEASE_KEY_ALIAS / SETHU_RELEASE_KEY_PASSWORD. Never ship a release
# signed with the public Android debug key.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

python3 "$ROOT/scripts/sync_version.py" --check >/dev/null
PROJECT_VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/version.json")"
PROJECT_VERSION_CODE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["androidVersionCode"])' "$ROOT/version.json")"
if [ -z "$PROJECT_VERSION" ] || [ -z "$PROJECT_VERSION_CODE" ]; then
    echo "Could not determine version/versionCode from Android/app/build.gradle.kts" >&2
    exit 2
fi
VERSION="${1:-$PROJECT_VERSION}"
if [ "$VERSION" != "$PROJECT_VERSION" ]; then
    echo "Version mismatch: requested $VERSION but Android/app/build.gradle.kts is $PROJECT_VERSION." >&2
    echo "Run ./scripts/bump-version.sh $VERSION first so downloadables get a consistent new version/versionCode." >&2
    exit 2
fi
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
mkdir -p "$DIST_DIR"

# Resolve a usable JDK.
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "${JAVA_HOME:-}/bin/java" ]; then
    for candidate in \
        "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" \
        "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home" \
        "/usr/lib/jvm/temurin-17-jdk-amd64" \
        "/usr/lib/jvm/java-17-openjdk-amd64"; do
        if [ -x "$candidate/bin/java" ]; then
            JAVA_HOME="$candidate"
            break
        fi
    done
fi
if [ -z "${JAVA_HOME:-}" ] && command -v /usr/libexec/java_home >/dev/null 2>&1; then
    JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || /usr/libexec/java_home 2>/dev/null || true)"
fi
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "$JAVA_HOME/bin/java" ]; then
    echo "Could not find a JDK (set JAVA_HOME to JDK 17+)." >&2
    exit 2
fi
export JAVA_HOME

# Resolve the Android SDK.
if [ -z "${ANDROID_HOME:-}" ]; then
    if [ -n "${ANDROID_SDK_ROOT:-}" ]; then
        ANDROID_HOME="$ANDROID_SDK_ROOT"
    elif [ -d "$HOME/Library/Android/sdk" ]; then
        ANDROID_HOME="$HOME/Library/Android/sdk"
    elif [ -d "$HOME/Android/Sdk" ]; then
        ANDROID_HOME="$HOME/Android/Sdk"
    elif [ -d "/usr/local/lib/android/sdk" ]; then
        ANDROID_HOME="/usr/local/lib/android/sdk"
    fi
fi
if [ -z "${ANDROID_HOME:-}" ] || [ ! -d "$ANDROID_HOME" ]; then
    echo "Android SDK not found (set ANDROID_HOME)." >&2
    exit 2
fi
export ANDROID_HOME
export ANDROID_SDK_ROOT="$ANDROID_HOME"

# Generate a dedicated local release keystore when none is provided. Keep it
# outside the repo and back it up: future updates must be signed by the same
# key (unlike the old public debug signing key).
RELEASE_KEYSTORE="${SETHU_RELEASE_STORE_FILE:-$HOME/.android/sethu-release.keystore}"
RELEASE_STORE_PASS="${SETHU_RELEASE_STORE_PASSWORD:-sethu-release}"
RELEASE_KEY_ALIAS="${SETHU_RELEASE_KEY_ALIAS:-sethu}"
RELEASE_KEY_PASS="${SETHU_RELEASE_KEY_PASSWORD:-sethu-release}"
if [ ! -f "$RELEASE_KEYSTORE" ]; then
    mkdir -p "$(dirname "$RELEASE_KEYSTORE")"
    chmod 700 "$(dirname "$RELEASE_KEYSTORE")" 2>/dev/null || true
    "$JAVA_HOME/bin/keytool" -genkeypair -v -keystore "$RELEASE_KEYSTORE" \
        -storepass "$RELEASE_STORE_PASS" -alias "$RELEASE_KEY_ALIAS" \
        -keypass "$RELEASE_KEY_PASS" -keyalg RSA -keysize 2048 -validity 10000 \
        -dname "CN=Sethu Release,O=Sethu,C=US" >/dev/null 2>&1
    chmod 600 "$RELEASE_KEYSTORE" 2>/dev/null || true
fi
export SETHU_RELEASE_STORE_FILE="$RELEASE_KEYSTORE"
export SETHU_RELEASE_STORE_PASSWORD="$RELEASE_STORE_PASS"
export SETHU_RELEASE_KEY_ALIAS="$RELEASE_KEY_ALIAS"
export SETHU_RELEASE_KEY_PASSWORD="$RELEASE_KEY_PASS"

echo "==> Building Sethu Android $VERSION (versionCode $PROJECT_VERSION_CODE, release-signed R8 APK + AAB)"
FINGERPRINT="$(python3 "$ROOT/scripts/release_metadata.py" fingerprint)"
echo "    Source fingerprint $FINGERPRINT"
(
    cd Android
    ./gradlew --no-daemon :app:testReleaseUnitTest :app:assembleRelease :app:bundleRelease \
        -PsethuVersionName="$VERSION" -PsethuVersionCode="$PROJECT_VERSION_CODE" \
        -PsethuBuildFingerprint="$FINGERPRINT" \
        -PsethuReleaseStoreFile="$SETHU_RELEASE_STORE_FILE" \
        -PsethuReleaseStorePassword="$SETHU_RELEASE_STORE_PASSWORD" \
        -PsethuReleaseKeyAlias="$SETHU_RELEASE_KEY_ALIAS" \
        -PsethuReleaseKeyPassword="$SETHU_RELEASE_KEY_PASSWORD"
)

APK_SOURCE="$ROOT/Android/app/build/outputs/apk/release/app-release.apk"
AAB_SOURCE="$ROOT/Android/app/build/outputs/bundle/release/app-release.aab"
MAPPING_SOURCE="$ROOT/Android/app/build/outputs/mapping/release/mapping.txt"
if [ ! -f "$APK_SOURCE" ]; then
    echo "Release APK not found at $APK_SOURCE" >&2
    exit 1
fi
if [ ! -f "$AAB_SOURCE" ]; then
    echo "Release AAB not found at $AAB_SOURCE" >&2
    exit 1
fi
if [ ! -s "$MAPPING_SOURCE" ]; then
    echo "R8 mapping not found at $MAPPING_SOURCE — release build was not minified" >&2
    exit 1
fi

# Verify the built APK actually carries the expected version metadata.
AAPT2=""
for candidate in "$ANDROID_HOME"/build-tools/*/aapt2; do
    if [ -x "$candidate" ]; then
        AAPT2="$candidate"
    fi
done
if [ -n "$AAPT2" ]; then
    # sed reads the whole stream (unlike head), avoiding SIGPIPE under pipefail
    # when aapt2 prints many badges for larger dependency sets.
    BADGING="$("$AAPT2" dump badging "$APK_SOURCE" 2>/dev/null | sed -n '1p')"
    if ! printf '%s\n' "$BADGING" | grep -q "versionCode='$PROJECT_VERSION_CODE'"; then
        echo "APK versionCode mismatch: expected $PROJECT_VERSION_CODE ($BADGING)" >&2
        exit 1
    fi
    if ! printf '%s\n' "$BADGING" | grep -q "versionName='$VERSION'"; then
        echo "APK versionName mismatch: expected $VERSION ($BADGING)" >&2
        exit 1
    fi
    echo "    Verified APK versionName=$VERSION versionCode=$PROJECT_VERSION_CODE"
fi

ARTIFACT_NAME="Sethu-${VERSION}-android.apk"
ARTIFACT_PATH="$DIST_DIR/$ARTIFACT_NAME"
AAB_NAME="Sethu-${VERSION}-android.aab"
AAB_PATH="$DIST_DIR/$AAB_NAME"
cp "$APK_SOURCE" "$ARTIFACT_PATH"
cp "$AAB_SOURCE" "$AAB_PATH"

echo "==> Writing checksums"
(
    cd "$DIST_DIR"
    TMP_SUMS="$(mktemp "${TMPDIR:-/tmp}/sethu-android-sums.XXXXXX")"
    if [ -f SHA256SUMS.txt ]; then
        grep -v -E "  ${ARTIFACT_NAME}$|  ${AAB_NAME}$" SHA256SUMS.txt > "$TMP_SUMS" || true
    fi
    shasum -a 256 "$ARTIFACT_NAME" "$AAB_NAME" >> "$TMP_SUMS"
    LC_ALL=C sort -k2 "$TMP_SUMS" -o "$TMP_SUMS"
    chmod 644 "$TMP_SUMS"
    mv "$TMP_SUMS" SHA256SUMS.txt
)
cat "$DIST_DIR/SHA256SUMS.txt"
METADATA_ARGS=(--platform android --version "$VERSION" --build "$PROJECT_VERSION_CODE" --fingerprint "$FINGERPRINT" --dist "$DIST_DIR")
if [ "$DIST_DIR" = "$ROOT/dist" ]; then
    METADATA_ARGS+=(--notes "$ROOT/docs/RELEASE_NOTES.md")
fi
python3 "$ROOT/scripts/release_metadata.py" record "${METADATA_ARGS[@]}"
echo "==> Android artifact ready: $ARTIFACT_PATH and $AAB_PATH"
