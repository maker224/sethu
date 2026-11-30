#!/usr/bin/env bash
# End-to-end smoke test: two local daemons, pairing, notification sync and
# resumable folder transfer through a local signaling/relay server.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/target/release"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sethu-smoke.XXXXXX")"
PIDS=""

cleanup() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null || true; done
  echo "--- artifacts in $TMP ---"
}
trap cleanup EXIT

"$BIN/sethu-signaling" --ws 127.0.0.1:18787 --relay 127.0.0.1:18788 \
  --public-host 127.0.0.1 >"$TMP/signaling.log" 2>&1 &
PIDS="$PIDS $!"

for _ in $(seq 1 50); do
  grep -q "signaling listening" "$TMP/signaling.log" && break
  sleep 0.2
done

SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19701 \
  "$BIN/sethu" --log debug daemon --signaling ws://127.0.0.1:18787 >"$TMP/a.log" 2>&1 &
PIDS="$PIDS $!"
SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19702 \
  "$BIN/sethu" --log debug daemon --signaling ws://127.0.0.1:18787 >"$TMP/b.log" 2>&1 &
PIDS="$PIDS $!"

sleep 2

code_out="$(SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19701 "$BIN/sethu" pair create)"
echo "$code_out"
code="$(echo "$code_out" | grep -oE '[0-9]{6}' | head -1)"
test -n "$code" || { echo "no pairing code"; exit 1; }

SETHU_HOME="$TMP/b" SETHU_CONTROL_PORT=19702 "$BIN/sethu" pair join "$code"
sleep 3

# Mark each paired device as belonging to the same person. Without this,
# notifications and files from the other device are deliberately ignored.
A_PEER="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19701 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
B_PEER="$(printf '{"cmd":"status"}\n' | nc -w 2 127.0.0.1 19702 | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["peers"][0]["id"])')"
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$A_PEER" | nc -w 2 127.0.0.1 19701 >/dev/null
printf '{"cmd":"set_trusted","id":"%s","trusted":true}\n' "$B_PEER" | nc -w 2 127.0.0.1 19702 >/dev/null

echo "--- status A ---"
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19701 "$BIN/sethu" status

echo "--- notification sync ---"
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19701 "$BIN/sethu" \
  notify --app smoke.test --title "Incoming call" --body "Alice" --category call
sleep 2
test -s "$TMP/b/received.jsonl" || { echo "notification not received"; exit 1; }
cat "$TMP/b/received.jsonl"

echo "--- folder transfer ---"
mkdir -p "$TMP/src/sub"
printf 'hello world' >"$TMP/src/hello.txt"
dd if=/dev/urandom of="$TMP/src/sub/random.bin" bs=1m count=3 2>/dev/null
SETHU_HOME="$TMP/a" SETHU_CONTROL_PORT=19701 "$BIN/sethu" send "$TMP/src"
for _ in $(seq 1 30); do
  if find "$TMP/b/inbox" -name 'random.bin' -size 3145728c | grep -q .; then break; fi
  sleep 1
done
find "$TMP/b/inbox" -type f -print
src_sum="$(cat "$TMP/src/hello.txt" "$TMP/src/sub/random.bin" | shasum | awk '{print $1}')"
dst_hello="$(find "$TMP/b/inbox" -name hello.txt | head -1)"
dst_bin="$(find "$TMP/b/inbox" -name random.bin | head -1)"
test -n "$dst_hello" && test -n "$dst_bin" || { echo "files missing"; exit 1; }
dst_sum="$(cat "$dst_hello" "$dst_bin" | shasum | awk '{print $1}')"
echo "source sha: $src_sum"
echo "received sha: $dst_sum"
test "$src_sum" = "$dst_sum" || { echo "checksum mismatch"; exit 1; }

echo "SMOKE TEST PASSED"
