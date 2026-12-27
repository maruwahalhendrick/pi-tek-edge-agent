#!/usr/bin/env bash
set -euo pipefail

# Isolated end-to-end smoke test for pi-tek-edge-agent (zero mutations to real $HOME).

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_HOME="$(mktemp -d /tmp/pi-tek-kit-test-XXXXXX)"
trap 'rm -rf "$TMP_HOME"' EXIT

echo "=== 1. Testing install.sh in isolated sandbox ($TMP_HOME) ==="
bash "${REPO_DIR}/install.sh" --lang en --home "$TMP_HOME"

BIN="${TMP_HOME}/.local/bin"
export HOME="$TMP_HOME"
export PATH="${BIN}:${PATH}"

echo "=== 2. Testing Layer 2 Helpers ==="
SYS_OUT="$(sys-diag | head -n 6)"
grep -q "RAM:" <<< "$SYS_OUT"
echo "  [PASS] sys-diag"

mkdir -p "${TMP_HOME}/demo"
echo "hello_edge" > "${TMP_HOME}/demo/sample.txt"
FF1="$(find-file --in "${TMP_HOME}/demo" sample)"
FF2="$(find-file --recent 5 "${TMP_HOME}/demo")"
grep -q "sample.txt" <<< "$FF1"
grep -q "sample.txt" <<< "$FF2"
echo "  [PASS] find-file (--in & --recent)"

# Test ENOENT sibling hint
ENOENT_OUT="$(find-file --in "${TMP_HOME}/does_not_exist" foo 2>&1 || true)"
if grep -q "HINT: siblings" <<< "$ENOENT_OUT"; then
    echo "  [PASS] find-file ENOENT sibling hint"
else
    echo "  [FAIL] find-file ENOENT hint missing: $ENOENT_OUT" >&2; exit 1
fi

# Test safe-trash arg-order agnostic dry-run & protected-path block
OUT_TRASH="$(safe-trash "${TMP_HOME}/demo/sample.txt" --dry-run)"
grep -q "\[DRY-RUN\]" <<< "$OUT_TRASH"
test -f "${TMP_HOME}/demo/sample.txt"
if safe-trash --dry-run /etc 2>/dev/null; then
    echo "  [FAIL] safe-trash failed to block /etc" >&2; exit 1
fi
echo "  [PASS] safe-trash (arg-order agnostic + protected block)"

DISK_OUT="$(disk-top -n 5 "${TMP_HOME}/demo")"
grep -q "DISK" <<< "$DISK_OUT"
if disk-top / 2>/dev/null; then
    echo "  [FAIL] disk-top failed to block '/'" >&2; exit 1
fi
echo "  [PASS] disk-top (scoped + root block)"

CALC_OUT="$(calc-bisnis hpp --items "coffee:2200, milk:1800, cup:1500" --harga 12000)"
grep -q '"total_hpp": 5500.0' <<< "$CALC_OUT"
echo "  [PASS] calc-bisnis (whitespace-forgiving nargs='+')"

echo "=== 3. Testing Hardware Auto-Detection & On-Demand Proxy (/health, /v1/models at 0 MB model RAM) ==="
TEST_PORT=19082
PI_TEK_PROXY_PORT="$TEST_PORT" PI_TEK_BACKEND_PORT=19083 python3 "${BIN}/pi-tek-ondemand-proxy.py" >"${TMP_HOME}/proxy.log" 2>&1 &
PROXY_PID=$!
trap 'kill "$PROXY_PID" 2>/dev/null || true; rm -rf "$TMP_HOME"' EXIT

for _ in $(seq 1 30); do
    if curl -sf --noproxy '*' "http://127.0.0.1:${TEST_PORT}/health" | grep -q "pi-tek-ondemand"; then
        break
    fi
    sleep 0.2
done
curl -sf --noproxy '*' "http://127.0.0.1:${TEST_PORT}/health" | grep -q "pi-tek-ondemand"
curl -sf --noproxy '*' "http://127.0.0.1:${TEST_PORT}/v1/models" | grep -q "lfm3-1.7b-tek"
echo "  [PASS] pi-tek-ondemand-proxy (/health & /v1/models live with 0 MB model RAM)"

kill "$PROXY_PID" 2>/dev/null || true
wait "$PROXY_PID" 2>/dev/null || true

echo "=== 4. Testing uninstall.sh ==="
bash "${REPO_DIR}/uninstall.sh"
test ! -e "${BIN}/pi-tek"
test ! -d "${TMP_HOME}/.pi/agent-tek"
echo "  [PASS] uninstall.sh clean"

echo ""
echo "ALL PLUG-AND-PLAY SMOKE TESTS PASSED!"
