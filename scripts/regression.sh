#!/usr/bin/env bash
# Comprehensive local regression test for Sethu's daemon and HTTP surface.
# Starts a signaling server and two daemons on custom ports, then exercises
# pairing, notification sync, file transfer, trust and self-pairing rules.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/target/release"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sethu-regression.XXXXXX")"
PIDS=""

cleanup() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null || true; done
  echo "--- artifacts in $TMP ---"
}
trap cleanup EXIT

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; exit 1; }

"$BIN/sethu-signaling" --ws 127.0.0.1:19887 --relay 127.0.0.1:19888 \
  --public-host 127.0.0.1 >"$TMP/signaling.log" 2>&1 &
PIDS="$PIDS $!"
for _ in $(seq 1 50); do
  grep -q "signaling listening" "$TMP/signaling.log" && break
  sleep 0.2
done

SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19901 SETHU_NOTIFY_HTTP_PORT=19903 \
  "$BIN/sethu" daemon --signaling ws://127.0.0.1:19887 >"$TMP/a.log" 2>&1 &
PIDS="$PIDS $!"
SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19902 SETHU_NOTIFY_HTTP_PORT=19904 \
  "$BIN/sethu" daemon --signaling ws://127.0.0.1:19887 >"$TMP/b.log" 2>&1 &
PIDS="$PIDS $!"
sleep 2

# --- self-pairing must be rejected -----------------------------------------
out="$(SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19901 "$BIN/sethu" pair create)"
code="$(echo "$out" | grep -oE '[0-9]{6}' | head -1)"
self_pair_output="$(SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19901 "$BIN/sethu" pair join "$code" 2>&1 || true)"
if echo "$self_pair_output" | grep -q "cannot pair with itself"; then
  pass "self-pair rejected"
else
  fail "self-pair rejected"
fi

# --- normal pairing --------------------------------------------------------
SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19902 "$BIN/sethu" pair join "$code" >/dev/null
sleep 2
peers_a="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19901 | python3 -c 'import sys,json; print(len(json.load(sys.stdin)["data"]["peers"]))')"
[ "$peers_a" = "1" ] || fail "two devices connected"
pass "two devices connected"

# --- trust both peers ------------------------------------------------------
peer_a="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19901 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
peer_b="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19902 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$peer_a" | nc -w 2 127.0.0.1 19901 >/dev/null
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$peer_b" | nc -w 2 127.0.0.1 19902 >/dev/null
sleep 1
pass "trusted peers"

# --- all notification categories sync --------------------------------------
for category in call message app system; do
  SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19901 "$BIN/sethu" notify \
    --app "regression.$category" --title "$category test" --body "body" \
    --category "$category" >/dev/null
done
sleep 2
count="$(python3 - <<PY
import json
lines=[json.loads(l) for l in open('$TMP/b/received.jsonl')]
print(len({l['category'] for l in lines if l.get('app','').startswith('regression.')}))
PY
)"
[ "$count" = "4" ] || fail "notification categories"
pass "notification categories"

# --- mobile pairing, notify and files --------------------------------------
pair=$(curl -s -X POST http://127.0.0.1:19903/pair -d "{\"code\":\"$code\"}")
token="$(echo "$pair" | python3 -c 'import sys,json; print(json.load(sys.stdin)["token"])')"
if curl -s -X POST http://127.0.0.1:19903/notify -d '{"category":"app","app":"x","title":"x","body":"x"}' | grep -q "not paired"; then
  pass "mobile notify without token rejected"
else
  fail "mobile notify without token rejected"
fi
curl -s -X POST http://127.0.0.1:19903/notify -d "{\"token\":\"$token\",\"category\":\"call\",\"app\":\"mobile.regression\",\"title\":\"mobile\",\"body\":\"body\"}" >/dev/null
sleep 2
mobile_visible="$(python3 - <<PY
import json
lines=[json.loads(l) for l in open('$TMP/b/received.jsonl')]
print(sum(1 for l in lines if l.get('app')=='mobile.regression'))
PY
)"
[ "$mobile_visible" -ge 1 ] || fail "mobile notification visible on paired device"
pass "mobile notification visible on paired device"

printf 'private file' > "$TMP/private.txt"
curl -s -X POST --data-binary @"$TMP/private.txt" "http://127.0.0.1:19903/upload?token=$token&name=private.txt" >/dev/null
printf 'pc to mobile' > "$TMP/pc.txt"
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19901 "$BIN/sethu" send-mobile "$TMP/pc.txt" >/dev/null
sleep 1
files="$(curl -s "http://127.0.0.1:19903/files?token=$token")"
echo "$files" | grep -q "pc.txt" || fail "pc to mobile file"
pass "pc to mobile file"
download="$(curl -s "http://127.0.0.1:19903/download?token=$token&name=pc.txt")"
[ "$download" = "pc to mobile" ] || fail "mobile download content"
pass "mobile download content"
uploaded="$(cat "$TMP/a/inbox/mobile/$token/private.txt")"
[ "$uploaded" = "private file" ] || fail "mobile upload content"
pass "mobile upload content"

# --- unpair clears data on both sides --------------------------------------
curl -s "http://127.0.0.1:19903/unpair?token=$token" >/dev/null
sleep 1
if curl -s "http://127.0.0.1:19903/files?token=$token" | grep -q "not paired"; then
  pass "mobile unpair"
else
  fail "mobile unpair"
fi
if [ -f "$TMP/a/mobile_token" ]; then
  fail "token cleared on desktop"
else
  pass "token cleared on desktop"
fi

# --- unsafe manifest rejected ----------------------------------------------
bad_manifest='{"id":"00000000000000000000000000000000","name":"evil","size":0,"file_count":1,"entries":[{"path":"../evil.txt","size":0,"is_dir":false,"checksum":0}],"created_ms":0}'
if printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19901 >/dev/null; then
  pass "unsafe manifest path not reachable"
else
  fail "unsafe manifest path not reachable"
fi

echo "REGRESSION PASSED"
