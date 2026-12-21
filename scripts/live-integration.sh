#!/usr/bin/env bash
# Live integration test against the official KDE Connect desktop daemon (macOS).
#
# - Downloads/caches the official KDE Connect 26.08.2 macOS DMG (or uses
#   KDC_OFFICIAL_DMG if set).
# - Starts an isolated DBus session + headless official daemon (QT offscreen).
# - Compiles Tools/LivePeerHarness with the Swift app sources (no Xcode project).
# - Runs a fresh pairing phase, then a pinned-certificate reconnect phase that
#   exercises ping, battery, clipboard, file/text/URL share, run commands,
#   notifications, MPRIS, system volume, remote keyboard, and unpair.
# - Backs up and restores any pre-existing ~/Library/Preferences/kdeconnect and
#   removes test artifacts (temp files, download test files, DBus, daemon, mount).
#
# Requires: macOS, swiftc, /opt/homebrew/bin/gdbus, port 1716 free.
set -euo pipefail
cd "$(dirname "$0")/.."

GDBUS="${GDBUS:-/opt/homebrew/bin/gdbus}"
DMG_URL="https://download.kde.org/stable/release-service/26.08.2/macos/kdeconnect-kde-macos-clang-arm64.dmg"
CACHE_DIR="${KDC_TEST_CACHE:-$HOME/Library/Caches/kdeconnect-swift-live-test}"
DMG="${KDC_OFFICIAL_DMG:-$CACHE_DIR/kdeconnect-kde-macos-clang-arm64.dmg}"
WORK="$(mktemp -d /tmp/kdc-live-test.XXXXXX)"
MOUNT="$WORK/official-mount"
DBUS_SOCKET="$WORK/dbus.sock"
PREF_DIR="$HOME/Library/Preferences/kdeconnect"
PREF_BACKUP="$WORK/prefs-backup"
HAD_PREF=0
DAEMON_PID=""
DBUS_PID=""
MOUNTED=0
HARNESS="$WORK/kdc-live-harness"

cleanup() {
    set +e
    if [ -f "$WORK/harness.pid" ]; then
        kill "$(cat "$WORK/harness.pid")" 2>/dev/null
    fi
    if [ -n "$DAEMON_PID" ]; then
        kill "$DAEMON_PID" 2>/dev/null
        wait "$DAEMON_PID" 2>/dev/null
    fi
    if [ -n "$DBUS_PID" ]; then
        kill "$DBUS_PID" 2>/dev/null
        wait "$DBUS_PID" 2>/dev/null
    fi
    if [ "$MOUNTED" -eq 1 ]; then
        hdiutil detach "$MOUNT" >/dev/null 2>&1
    fi
    rm -rf "$PREF_DIR"
    if [ "$HAD_PREF" -eq 1 ] && [ -d "$PREF_BACKUP" ]; then
        mv "$PREF_BACKUP" "$PREF_DIR"
    fi
    rm -f "$HOME/Downloads"/kdc-live-upload-*.bin 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

if [ ! -f "$DMG" ]; then
    mkdir -p "$(dirname "$DMG")"
    echo "Downloading official KDE Connect 26.08.2 daemon DMG..."
    curl -sL --fail --max-time 300 -o "$DMG.part" "$DMG_URL"
    mv "$DMG.part" "$DMG"
fi

if ! command -v "$GDBUS" >/dev/null 2>&1; then
    echo "Missing gdbus at $GDBUS (brew install glib)" >&2
    exit 2
fi

if lsof -nP -iTCP:1716 -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port 1716 is already in use; stop any KDE Connect daemon/app first." >&2
    exit 2
fi
if pgrep -f 'KDE Connect Swift.app/Contents/MacOS/KDE Connect Swift' >/dev/null 2>&1; then
    echo "A KDE Connect Swift app instance is running; stop it before running the live daemon test." >&2
    exit 2
fi

mkdir -p "$MOUNT"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null
MOUNTED=1
OFFICIAL_APP="$MOUNT/KDE Connect.app/Contents"
if [ ! -x "$OFFICIAL_APP/MacOS/kdeconnectd" ]; then
    echo "Official daemon binary not found in mounted DMG." >&2
    exit 2
fi

if [ -e "$PREF_DIR" ]; then
    HAD_PREF=1
    mv "$PREF_DIR" "$PREF_BACKUP"
fi

cat > "$WORK/dbus.conf" <<XML
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=$DBUS_SOCKET</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
XML

"$OFFICIAL_APP/MacOS/dbus-daemon" --config-file="$WORK/dbus.conf" --nofork >"$WORK/dbus.log" 2>&1 &
DBUS_PID=$!
for _ in $(seq 1 50); do
    [ -S "$DBUS_SOCKET" ] && break
    sleep 0.1
done

DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCKET" \
QT_QPA_PLATFORM=offscreen \
QT_LOGGING_RULES='kdeconnect.*=true' \
    "$OFFICIAL_APP/MacOS/kdeconnectd" --replace >"$WORK/daemon.log" 2>&1 &
DAEMON_PID=$!
for _ in $(seq 1 80); do
    if DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCKET" "$GDBUS" call --session \
        --dest org.kde.kdeconnect --object-path /modules/kdeconnect \
        --method org.kde.kdeconnect.daemon.selfId >/dev/null 2>&1; then
        break
    fi
    sleep 0.1
done

echo "Compiling live peer harness..."
set +e
swiftc -suppress-warnings -swift-version 6 -target arm64-apple-macos14.0 -parse-as-library \
    Sources/App/AppInfo.swift \
    $(find Sources/KDCProtocol Sources/KDCCrypto Sources/KDCDiscovery Sources/KDCTransport \
        Sources/KDCPairing Sources/KDCDeviceManager Sources/KDCPlugins Sources/KDCAppSupport \
        -name '*.swift') \
    Tools/LivePeerHarness/main.swift \
    -o "$HARNESS" >"$WORK/compile.log" 2>&1
COMPILE_STATUS=$?
set -e
if [ $COMPILE_STATUS -ne 0 ]; then
    echo "Harness compilation failed:" >&2
    tail -40 "$WORK/compile.log" >&2
    exit 1
fi

ROOT="$WORK/harness-root"
rm -rf "$ROOT"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCKET"

echo "=== Phase 0: Swift UDP broadcast discovered by official daemon (incoming connection) ==="
KDC_LIVE_ROOT="$WORK/discovery-root" KDC_LIVE_NO_AUTOCONNECT=1 KDC_LIVE_DISCOVERY_CHECK=1 \
    "$HARNESS" >"$WORK/phase0.out" 2>&1 || {
        echo "Phase 0 failed:" >&2
        tail -60 "$WORK/phase0.out" >&2
        tail -40 "$WORK/daemon.log" >&2
        exit 1
    }
grep -E '^(PASS|FAIL|SKIP|LIVE_SUMMARY|EVENT connected)' "$WORK/phase0.out"

echo "=== Phase 1: fresh pairing (official initiates, Swift accepts) ==="
KDC_LIVE_ROOT="$ROOT" KDC_LIVE_PAIR_ONLY=1 KDC_LIVE_KEEP_PAIRED=1 \
    "$HARNESS" >"$WORK/phase1.out" 2>&1 || {
        echo "Phase 1 failed:" >&2
        tail -60 "$WORK/phase1.out" >&2
        tail -40 "$WORK/daemon.log" >&2
        exit 1
    }
grep -E '^(PASS|FAIL|SKIP|LIVE_SUMMARY|EVENT connected)' "$WORK/phase1.out"

echo "=== Phase 2: pinned-certificate reconnect + full plugin matrix ==="
KDC_LIVE_ROOT="$ROOT" "$HARNESS" >"$WORK/phase2.out" 2>&1 || {
    echo "Phase 2 failed:" >&2
    tail -80 "$WORK/phase2.out" >&2
    tail -40 "$WORK/daemon.log" >&2
    exit 1
}
grep -E '^(PASS|FAIL|SKIP|LIVE_SUMMARY|EVENT connected)' "$WORK/phase2.out"
if grep -q 'LIVE_SUMMARY.*failed=[1-9]' "$WORK/phase2.out"; then
    echo "Live integration reported failures." >&2
    exit 1
fi
if grep -q 'discarding unsupported packet "kdeconnect.runcommand.output"' "$WORK/daemon.log"; then
    echo "FAIL: official daemon logged unsupported kdeconnect.runcommand.output packets (bug 64N75288)." >&2
    exit 1
fi
echo "PASS no unsupported kdeconnect.runcommand.output packets were sent to the official peer"
echo "Live integration complete: all checks passed."
