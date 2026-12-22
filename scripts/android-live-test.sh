#!/usr/bin/env bash
# Live integration test for the Sethu Android APK against the official KDE
# Connect desktop daemon (26.08.2 macOS DMG) running in an isolated DBus session.
#
# Flow (fresh app install on an emulator):
#   - discovers daemon through a UDP discovery relay (10.0.2.2 -> host)
#   - connects outbound, requests pairing, compares the verification code with
#     the official daemon, accepts pairing on the daemon, checks pinned reconnect
#   - verifies battery both ways, ping both ways, notifications Android -> Mac,
#     notification listener forwarding, Find My Phone ringing/stop, remote unpair
#
# Requires: macOS, Android SDK + booted emulator (or AVD Medium_Phone), JDK 17,
# gdbus (/opt/homebrew/bin/gdbus), port 1716 free, dist/Sethu-*-android.apk.
# Set ANDROID_SERIAL / AVD / SECONDS between steps if needed.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

ADB="${ADB:-$HOME/Library/Android/sdk/platform-tools/adb}"
EMULATOR="${EMULATOR:-$HOME/Library/Android/sdk/emulator/emulator}"
GDBUS="${GDBUS:-/opt/homebrew/bin/gdbus}"
AVD="${AVD:-Medium_Phone}"
DMG_URL="https://download.kde.org/stable/release-service/26.08.2/macos/kdeconnect-kde-macos-clang-arm64.dmg"
CACHE_DIR="${KDC_TEST_CACHE:-$HOME/Library/Caches/kdeconnect-swift-live-test}"
DMG="${KDC_OFFICIAL_DMG:-$CACHE_DIR/kdeconnect-kde-macos-clang-arm64.dmg}"
WORK="$(mktemp -d /tmp/sethu-android-live.XXXXXX)"
MOUNT="$WORK/official-mount"
DBUS_SOCKET="$WORK/dbus.sock"
PREF_DIR="$HOME/Library/Preferences/kdeconnect"
PREF_BACKUP="$WORK/prefs-backup"
HAD_PREF=0
DAEMON_PID=""
DBUS_PID=""
RELAY_PID=""
STARTED_EMULATOR=0
EMULATOR_PID=""
MOUNTED=0
PASS_COUNT=0
FAIL_COUNT=0

cleanup() {
    set +e
    [ -n "$RELAY_PID" ] && kill "$RELAY_PID" 2>/dev/null
    [ -n "$DAEMON_PID" ] && kill "$DAEMON_PID" 2>/dev/null
    [ -n "$DBUS_PID" ] && kill "$DBUS_PID" 2>/dev/null
    if [ "$MOUNTED" -eq 1 ]; then
        hdiutil detach "$MOUNT" >/dev/null 2>&1
    fi
    rm -rf "$PREF_DIR"
    if [ "$HAD_PREF" -eq 1 ] && [ -d "$PREF_BACKUP" ]; then
        mv "$PREF_BACKUP" "$PREF_DIR"
    fi
    if [ "$STARTED_EMULATOR" -eq 1 ]; then
        "$ADB" emu kill >/dev/null 2>&1 || true
        [ -n "$EMULATOR_PID" ] && kill "$EMULATOR_PID" 2>/dev/null
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

pass() { PASS_COUNT=$((PASS_COUNT + 1)); echo "PASS $*"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); echo "FAIL $*" >&2; }
check() { # check <description> <command...>
    local description="$1"; shift
    if "$@"; then pass "$description"; else fail "$description"; fi
}

if [ ! -x "$ADB" ]; then echo "adb not found at $ADB" >&2; exit 2; fi
if [ ! -x "$GDBUS" ]; then echo "gdbus not found at $GDBUS (brew install glib)" >&2; exit 2; fi
if lsof -nP -iTCP:1716 -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port 1716 is already in use; stop any KDE Connect daemon/app first." >&2
    exit 2
fi
APK="${APK:-$(ls -t "$ROOT"/dist/Sethu-*-android.apk 2>/dev/null | head -1 || true)}"
if [ -z "$APK" ]; then
    echo "No dist/Sethu-*-android.apk found; run scripts/build-android.sh first." >&2
    exit 2
fi
echo "Using APK: $APK"

# --- Emulator ---------------------------------------------------------------
if ! "$ADB" get-state >/dev/null 2>&1; then
    if ! "$EMULATOR" -list-avds 2>/dev/null | grep -qx "$AVD"; then
        echo "No running emulator and AVD '$AVD' not found." >&2
        exit 2
    fi
    echo "Starting headless emulator $AVD..."
    nohup "$EMULATOR" -avd "$AVD" -no-window -no-audio -no-boot-anim \
        -gpu swiftshader_indirect -no-snapshot-load >"$WORK/emulator.log" 2>&1 &
    EMULATOR_PID=$!
    STARTED_EMULATOR=1
fi
"$ADB" wait-for-device
for _ in $(seq 1 180); do
    [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
    sleep 2
done
if [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "1" ]; then
    echo "Emulator did not finish booting." >&2
    exit 2
fi

# --- UI automation helper ---------------------------------------------------
cat > "$WORK/ui.py" <<'PYHELPER'
import os, re, subprocess, sys, time, xml.etree.ElementTree as ET
ADB = os.environ['ADB']
ACTION = sys.argv[1]
ARG = sys.argv[2] if len(sys.argv) > 2 else ''
TIMEOUT = float(sys.argv[3]) if len(sys.argv) > 3 else 12.0

def dump():
    for _ in range(3):
        subprocess.run([ADB, 'shell', 'uiautomator', 'dump', '/sdcard/window.xml'],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        raw = subprocess.run([ADB, 'shell', 'cat', '/sdcard/window.xml'],
                             capture_output=True, text=True).stdout
        if raw.strip().startswith('<?xml'):
            break
        time.sleep(0.3)
    try:
        return ET.fromstring(raw)
    except Exception:
        return ET.Element('empty')

def nodes(tree):
    result = []
    for node in tree.iter('node'):
        text = node.attrib.get('text', '')
        bounds = node.attrib.get('bounds', '')
        m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', bounds)
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            result.append((text, x1, y1, x2, y2))
    return result

def all_text(tree):
    return '\n'.join(n[0] for n in nodes(tree) if n[0])

def swipe_content_up():
    subprocess.run([ADB, 'shell', 'input', 'swipe', '540', '1800', '540', '900', '250'])

def swipe_content_down():
    subprocess.run([ADB, 'shell', 'input', 'swipe', '540', '700', '540', '1900', '250'])

def swipe_to_top():
    for _ in range(7):
        swipe_content_down()

def wait_for(substr):
    deadline = time.time() + TIMEOUT
    attempts = 0
    checked_top = False
    while time.time() < deadline:
        if substr in all_text(dump()):
            return True
        if not checked_top:
            swipe_to_top()
            checked_top = True
            if substr in all_text(dump()):
                return True
        if attempts < 5:
            swipe_content_up()
        else:
            swipe_to_top()
            attempts = -1
        attempts += 1
        time.sleep(0.3)
    return False

def wait_absent(substr):
    deadline = time.time() + TIMEOUT
    attempts = 0
    checked_top = False
    while time.time() < deadline:
        if substr not in all_text(dump()):
            return True
        if not checked_top:
            swipe_to_top()
            checked_top = True
            if substr not in all_text(dump()):
                return True
        if attempts < 5:
            swipe_content_up()
        else:
            swipe_to_top()
            attempts = -1
        attempts += 1
        time.sleep(0.3)
    return False

def find_tap(target, exact=True):
    # Try current screen, then scroll to top/bottom and retry.
    for attempt in range(5):
        tree = dump()
        matches = [n for n in nodes(tree) if (n[0] == target if exact else target in n[0])]
        if matches:
            _, x1, y1, x2, y2 = matches[0]
            subprocess.run([ADB, 'shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2)])
            return True
        if attempt < 2:
            subprocess.run([ADB, 'shell', 'input', 'swipe', '540', '700', '540', '1900', '200'])
        else:
            subprocess.run([ADB, 'shell', 'input', 'swipe', '540', '1900', '540', '700', '200'])
        time.sleep(0.6)
    return False

if ACTION == 'wait':
    sys.exit(0 if wait_for(ARG) else 1)
elif ACTION == 'wait_absent':
    sys.exit(0 if wait_absent(ARG) else 1)
elif ACTION == 'tap':
    sys.exit(0 if find_tap(ARG, exact=True) else 1)
elif ACTION == 'tap_contains':
    sys.exit(0 if find_tap(ARG, exact=False) else 1)
elif ACTION == 'has':
    sys.exit(0 if ARG in all_text(dump()) else 1)
elif ACTION == 'get_id':
    tree = dump()
    m = re.search(r'Device ID:\s*([0-9a-fA-F]{32,38})', all_text(tree))
    if m:
        print(m.group(1)); sys.exit(0)
    sys.exit(1)
elif ACTION == 'get_code':
    tree = dump()
    m = re.search(r'(?:Pairing code:|Verification code:)\s*([0-9A-F]{8})', all_text(tree))
    if m:
        print(m.group(1)); sys.exit(0)
    sys.exit(1)
elif ACTION == 'dump':
    print(all_text(dump())); sys.exit(0)
else:
    sys.exit(2)
PYHELPER
export ADB
ui() { python3 "$WORK/ui.py" "$@"; }
wait_ui() { ui wait "$1" "${2:-15}"; }

# --- Official KDE Connect daemon -------------------------------------------
if [ ! -f "$DMG" ]; then
    mkdir -p "$(dirname "$DMG")"
    echo "Downloading official KDE Connect 26.08.2 daemon DMG..."
    curl -sL --fail --max-time 300 -o "$DMG.part" "$DMG_URL"
    mv "$DMG.part" "$DMG"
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
for _ in $(seq 1 50); do [ -S "$DBUS_SOCKET" ] && break; sleep 0.1; done
DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCKET" \
QT_QPA_PLATFORM=offscreen \
QT_LOGGING_RULES='kdeconnect.*=true' \
    "$OFFICIAL_APP/MacOS/kdeconnectd" --replace >"$WORK/daemon.log" 2>&1 &
DAEMON_PID=$!
export DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCKET"
for _ in $(seq 1 80); do
    if "$GDBUS" call --session --dest org.kde.kdeconnect --object-path /modules/kdeconnect \
        --method org.kde.kdeconnect.daemon.selfId >/dev/null 2>&1; then break; fi
    sleep 0.1
done
SELF_ID_OUT="$("$GDBUS" call --session --dest org.kde.kdeconnect --object-path /modules/kdeconnect \
    --method org.kde.kdeconnect.daemon.selfId)"
DAEMON_ID="$(printf '%s' "$SELF_ID_OUT" | sed -n "s/.*'\([0-9a-fA-F]\{32,38\}\)'.*/\1/p")"
if [ -z "$DAEMON_ID" ]; then
    echo "Could not read official daemon selfId: $SELF_ID_OUT" >&2
    exit 2
fi
echo "Official daemon device ID: $DAEMON_ID"
"$GDBUS" call --session --dest org.kde.kdeconnect --object-path /modules/kdeconnect \
    --method org.kde.kdeconnect.daemon.forceOnNetworkChange >/dev/null 2>&1 || true

# --- UDP discovery relay for emulator NAT (10.0.2.2:2716 -> daemon identity)
cat > "$WORK/relay.py" <<PYRELAY
import json, socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('0.0.0.0', 2716))
while True:
    data, addr = s.recvfrom(65536)
    try:
        pkt = json.loads(data.decode())
        if pkt.get('type') == 'kdeconnect.identity':
            reply = {
                'id': int(time.time() * 1000),
                'type': 'kdeconnect.identity',
                'body': {
                    'deviceId': '$DAEMON_ID',
                    'deviceName': 'MacBook',
                    'deviceType': 'laptop',
                    'protocolVersion': 8,
                    'incomingCapabilities': [],
                    'outgoingCapabilities': [],
                    'tcpPort': 1716
                }
            }
            s.sendto((json.dumps(reply) + '\n').encode(), addr)
    except Exception:
        pass
PYRELAY
python3 "$WORK/relay.py" >"$WORK/relay.log" 2>&1 &
RELAY_PID=$!

# --- Install and launch Android app ----------------------------------------
"$ADB" uninstall com.maker224.sethu >/dev/null 2>&1 || true
"$ADB" install "$APK" >/dev/null
"$ADB" shell pm grant com.maker224.sethu android.permission.POST_NOTIFICATIONS >/dev/null 2>&1 || true
"$ADB" shell cmd notification allow_listener \
    com.maker224.sethu/com.maker224.sethu.SethuNotificationListener >/dev/null 2>&1 || true
"$ADB" shell am start -n com.maker224.sethu/.MainActivity >/dev/null
check "app launches and engine initializes" wait_ui "Ready • discoverable on Wi-Fi" 20
ANDROID_ID="$(ui get_id)" || { echo "Could not read Android device ID" >&2; exit 1; }
echo "Android device ID: $ANDROID_ID"

# Add manual host 10.0.2.2:2716 through the UI.
check "manual host field available" ui tap "192.168.1.50 or 192.168.1.50:1716"
"$ADB" shell input text '10.0.2.2:2716'
ui tap "Add host" >/dev/null
check "discovers MacBook via UDP relay" wait_ui "MacBook" 15
check "Connect button available" ui tap "Connect"
check "connects outbound with TLS identity exchange" wait_ui "Connected • Not paired" 15

# Pairing: Android requests, daemon code must match.
check "Pair button available" ui tap "Pair"
check "pairing code shown" wait_ui "Pairing code:" 10
sleep 0.5
ANDROID_CODE="$(ui get_code)"
DEV="/modules/kdeconnect/devices/$ANDROID_ID"
OFFICIAL_CODE="$("$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV" \
    --method org.kde.kdeconnect.device.verificationKey 2>/dev/null | sed -n "s/.*'\([0-9A-F]\{8\}\)'.*/\1/p")"
if [ -n "$ANDROID_CODE" ] && [ "$ANDROID_CODE" = "$OFFICIAL_CODE" ]; then
    pass "pairing verification code matches official daemon ($ANDROID_CODE)"
else
    fail "pairing verification code mismatch (android=$ANDROID_CODE official=$OFFICIAL_CODE)"
fi
"$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV" \
    --method org.kde.kdeconnect.device.acceptPairing >/dev/null 2>&1
check "pairing completes and pins certificate" wait_ui "Connected • Paired" 15
DAEMON_PAIRED="$("$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV" \
    --method org.kde.kdeconnect.device.isPaired 2>/dev/null || true)"
if printf '%s' "$DAEMON_PAIRED" | grep -q true; then
    pass "official daemon reports paired"
else
    fail "official daemon reports unpaired after pairing ($DAEMON_PAIRED)"
fi
check "remote battery update shown from Mac" wait_ui "Mac battery:" 20

# Battery Android -> daemon.
BATTERY_OK=0
for _ in $(seq 1 20); do
    CHARGE_OUT="$("$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV/battery" \
        --method org.freedesktop.DBus.Properties.Get org.kde.kdeconnect.device.battery charge 2>/dev/null || true)"
    if printf '%s' "$CHARGE_OUT" | grep -qE '<-?[0-9]+>'; then BATTERY_OK=1; break; fi
    sleep 0.5
done
if [ "$BATTERY_OK" -eq 1 ]; then
    pass "Android battery update received by official daemon ($CHARGE_OUT)"
else
    fail "Android battery update not received by official daemon"
fi

# Ping both directions.
"$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV/ping" \
    --method org.kde.kdeconnect.device.ping.sendPing "Live ping from Mac" >/dev/null 2>&1 || true
check "ping from Mac received by Android" wait_ui "Live ping from Mac" 15
check "Ping button available on Android" ui tap "Ping"
check "ping from Android sent" wait_ui "Ping sent to" 15

# Notifications Android -> daemon (test notification button + listener forwarding).
active_count() {
    "$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV/notifications" \
        --method org.kde.kdeconnect.device.notifications.activeNotifications 2>/dev/null \
        | python3 -c "import re,sys; print(len(re.findall(r\"'([^']*)'\", sys.stdin.read())))" 2>/dev/null || echo 0
}
BEFORE_TEST_NOTIF="$(active_count)"
check "Send test notification button available" ui tap "Send test notification"
check "test notification sent to Mac" wait_ui "Test notification sent to" 15
NOTIF_OK=0
for _ in $(seq 1 20); do
    AFTER_TEST_NOTIF="$(active_count)"
    if [ "$AFTER_TEST_NOTIF" -gt "$BEFORE_TEST_NOTIF" ]; then NOTIF_OK=1; break; fi
    sleep 0.5
done
if [ "$NOTIF_OK" -eq 1 ]; then
    pass "test notification received by official daemon (active=$AFTER_TEST_NOTIF)"
else
    fail "test notification not received by official daemon (before=$BEFORE_TEST_NOTIF after=$AFTER_TEST_NOTIF)"
fi
BEFORE_LISTENER="$(active_count)"
"$ADB" shell cmd notification post -t 'Live Mail' live_tag 'Live notification body' >/dev/null 2>&1 || true
LISTENER_OK=0
for _ in $(seq 1 20); do
    AFTER_LISTENER="$(active_count)"
    if [ "$AFTER_LISTENER" -gt "$BEFORE_LISTENER" ]; then LISTENER_OK=1; break; fi
    sleep 0.5
done
if [ "$LISTENER_OK" -eq 1 ]; then
    pass "Android notification listener forwarded a posted notification (active=$AFTER_LISTENER)"
else
    fail "Android notification listener did not forward notification"
fi

# Find My Phone ring -> stop via UI.
"$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV/findmyphone" \
    --method org.kde.kdeconnect.device.findmyphone.ring >/dev/null 2>&1 || true
check "Find My Phone rings on Android" wait_ui "FIND MY PHONE RINGING" 15
check "Stop ringing button available" ui tap "Stop ringing"
check "Find My Phone stops ringing" ui wait_absent "FIND MY PHONE RINGING" 10

# Relaunch the app to verify automatic pinned-certificate reconnect.
"$ADB" shell am force-stop com.maker224.sethu
"$ADB" shell am start -n com.maker224.sethu/.MainActivity >/dev/null
check "pinned-certificate auto-reconnect after app restart" wait_ui "Connected • Paired" 25

# Remote unpair from daemon.
"$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV" \
    --method org.kde.kdeconnect.device.unpair >/dev/null 2>&1 || true
UNPAIRED_OK=0
for _ in $(seq 1 20); do
    if ui has "Not paired" >/dev/null 2>&1; then UNPAIRED_OK=1; break; fi
    sleep 0.5
done
if [ "$UNPAIRED_OK" -eq 1 ]; then
    pass "unpair from Mac removes pairing on Android"
else
    fail "remote unpair not reflected on Android"
fi
DAEMON_PAIRED_AFTER="$("$GDBUS" call --session --dest org.kde.kdeconnect --object-path "$DEV" \
    --method org.kde.kdeconnect.device.isPaired 2>/dev/null || true)"
if printf '%s' "$DAEMON_PAIRED_AFTER" | grep -q false; then
    pass "official daemon reports unpaired after unpair"
else
    fail "official daemon still paired after unpair ($DAEMON_PAIRED_AFTER)"
fi

echo "ANDROID_LIVE_SUMMARY passed=$PASS_COUNT failed=$FAIL_COUNT"
if [ "$FAIL_COUNT" -ne 0 ]; then exit 1; fi
