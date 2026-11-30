#!/usr/bin/env bash
# Like smoke.sh but forces both daemons to advertise no direct addresses, so
# the QUIC connection must be established through the UDP relay.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/target/release"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sethu-relay.XXXXXX")"
PIDS=""

cleanup() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null || true; done
  echo "--- artifacts in $TMP ---"
}
trap cleanup EXIT

"$BIN/sethu-signaling" --ws 127.0.0.1:18887 --relay 127.0.0.1:18888 \
  --public-host 127.0.0.1 >"$TMP/signaling.log" 2>&1 &
PIDS="$PIDS $!"

for _ in $(seq 1 50); do
  grep -q "signaling listening" "$TMP/signaling.log" && break
  sleep 0.2
done

SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19801 SETHU_RELAY_ONLY=1 \
  "$BIN/sethu" daemon --signaling ws://127.0.0.1:18887 >"$TMP/a.log" 2>&1 &
PIDS="$PIDS $!"
SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19802 SETHU_RELAY_ONLY=1 \
  "$BIN/sethu" daemon --signaling ws://127.0.0.1:18887 >"$TMP/b.log" 2>&1 &
PIDS="$PIDS $!"
sleep 2

code_out="$(SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19801 "$BIN/sethu" pair create)"
code="$(echo "$code_out" | grep -oE '[0-9]{6}' | head -1)"
test -n "$code" || { echo "no code"; exit 1; }
SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19802 "$BIN/sethu" pair join "$code"
sleep 4

A_PEER="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19801 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
B_PEER="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19802 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$A_PEER" | nc -w 2 127.0.0.1 19801 >/dev/null
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$B_PEER" | nc -w 2 127.0.0.1 19802 >/dev/null

echo "--- status A ---"
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19801 "$BIN/sethu" status
grep -q '"relayed": true' <(SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19801 "$BIN/sethu" status) || {
  echo "peer was not connected through relay"; exit 1;
}

echo "--- notification through relay ---"
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19801 "$BIN/sethu" \
  notify --app relay.test --title "Relayed" --body "works" --category message
sleep 2
test -s "$TMP/b/received.jsonl" || { echo "notification not received"; exit 1; }
cat "$TMP/b/received.jsonl"

echo "RELAY SMOKE TEST PASSED"
