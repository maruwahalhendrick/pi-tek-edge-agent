#!/usr/bin/env bash
set -euo pipefail

# pi-tek-edge-agent: 1-Command Plug-and-Play Offline Edge Agent Installer (Linux)
# Supports legacy AVX1 laptops (e.g. ThinkPad E430, 5.6 GiB RAM, no GPU) and modern Linux systems.

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
LANG_CODE="en"
DO_MODEL=0
DO_LLAMACPP=0
DO_SYSTEMD=0
MODEL_URL="${PI_TEK_MODEL_URL:-https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/main/LFM3-1.7B-Q4_K_M.gguf}"
TARGET_HOME="${HOME}"

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Options:
  --lang en|id           System prompt language (default: en; use 'id' for Indonesian)
  --download-model       Download Q4_K_M GGUF model into ~/models/pi-tek/ (~1.05 GiB)
  --model-url URL        Custom GGUF URL (e.g. your fine-tuned LFM3-1.7B-pi-tek-v2-Q4_K_M.gguf)
  --install-llamacpp     Download latest prebuilt Linux x64 llama-server into ~/.local/bin
  --enable-proxy         Install & enable systemd --user pi-tek-proxy.service (0 MB idle RAM)
  --home DIR             Override target HOME (for isolated sandbox testing)
  -h, --help             Show this help
EOF
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --lang) LANG_CODE="${2:-en}"; shift 2 ;;
        --download-model) DO_MODEL=1; shift ;;
        --model-url) MODEL_URL="${2:-}"; DO_MODEL=1; shift 2 ;;
        --install-llamacpp) DO_LLAMACPP=1; shift ;;
        --enable-proxy) DO_SYSTEMD=1; shift ;;
        --home) TARGET_HOME="${2:-$HOME}"; shift 2 ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage ;;
    esac
done

case "$LANG_CODE" in
    en|id) ;;
    *) echo "ERROR: --lang must be 'en' or 'id'" >&2; exit 1 ;;
esac

BIN_DIR="${TARGET_HOME}/.local/bin"
AGENT_DIR="${TARGET_HOME}/.pi/agent-tek"
EXT_DIR="${AGENT_DIR}/extensions/pi-tek-guard"
MODEL_DIR="${TARGET_HOME}/models/pi-tek"
SYSTEMD_DIR="${TARGET_HOME}/.config/systemd/user"

mkdir -p "$BIN_DIR" "$EXT_DIR" "$MODEL_DIR"

echo "============================================================"
echo "  pi-tek-edge-agent — Offline Three-Layer Edge Agent Setup"
echo "============================================================"

# 1. Hardware Auto-Detection Report
PHYS_CORES="$(python3 - <<'PY'
import glob, os
seen = set()
for d in glob.glob("/sys/devices/system/cpu/cpu[0-9]*"):
    try:
        seen.add((open(d+"/topology/physical_package_id").read().strip(), open(d+"/topology/core_id").read().strip()))
    except Exception:
        pass
print(len(seen) if seen else max(1, (os.cpu_count() or 2) // 2))
PY
)"
RAM_GB="$(awk '/^MemTotal:/ {printf "%.2f", $2/1048576}' /proc/meminfo 2>/dev/null || echo "?")"
SIMD="Scalar/Other"
if grep -qE '\bavx2\b' /proc/cpuinfo 2>/dev/null; then
    SIMD="AVX2"
elif grep -qE '\bavx\b' /proc/cpuinfo 2>/dev/null; then
    SIMD="AVX1 (Legacy — auto-enforcing physical-core pinning & Q4_K_M, speculative decoding OFF)"
fi
echo "[HW] Physical cores : ${PHYS_CORES} (auto-pinned 1 thread/physical core)"
echo "[HW] Total RAM      : ${RAM_GB} GiB"
echo "[HW] CPU SIMD       : ${SIMD}"

# 2. Install Layer 2 CLI Helpers & Layer 3 Runner/Proxy
echo "[1/4] Installing CLI helpers & on-demand proxy into ${BIN_DIR}..."
for f in pi-tek pi-tek-ondemand-proxy.py sys-diag find-file safe-trash disk-top calc-bisnis; do
    cp "${REPO_DIR}/bin/${f}" "${BIN_DIR}/${f}"
    chmod +x "${BIN_DIR}/${f}"
done

# 3. Install Layer 1 Guardrail & Agent Profile (models.json + settings.json + system.md)
echo "[2/4] Installing Layer 1 pi-tek-guard & profile (${LANG_CODE}) into ${AGENT_DIR}..."
cp "${REPO_DIR}/guard/pi-tek-guard.ts" "${EXT_DIR}/index.ts"
cp "${REPO_DIR}/prompts/system.${LANG_CODE}.md" "${AGENT_DIR}/system.md"

cat > "${AGENT_DIR}/models.json" <<'JSON'
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "local-lfm3-tek": {
      "name": "Local LFM3-1.7B Tek (Offline)",
      "baseUrl": "http://127.0.0.1:18082/v1",
      "api": "openai-completions",
      "apiKey": "local-llama-cpp",
      "authHeader": true,
      "models": [
        {
          "id": "lfm3-1.7b-tek",
          "name": "LFM3-1.7B Tek (Offline)",
          "reasoning": false,
          "input": ["text"],
          "contextWindow": 8192,
          "maxTokens": 768,
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        }
      ]
    }
  }
}
JSON

cat > "${AGENT_DIR}/settings.json" <<'JSON'
{
  "$schema": "https://pi.dev/schemas/settings.schema.json",
  "defaultProvider": "local-lfm3-tek",
  "defaultModel": "lfm3-1.7b-tek",
  "defaultThinkingLevel": "off",
  "enabledModels": ["local-lfm3-tek/lfm3-1.7b-tek"],
  "compaction": { "enabled": true, "reserveTokens": 1024, "keepRecentTokens": 1536 },
  "packages": [],
  "cacheWarming": "off"
}
JSON

# 4. Optional prebuilt llama.cpp binary download (Ubuntu x64)
if [ "$DO_LLAMACPP" -eq 1 ]; then
    echo "[3/4] Downloading latest prebuilt Linux x64 llama-server..."
    python3 - "${BIN_DIR}" <<'PY'
import json, os, shutil, sys, tarfile, tempfile, urllib.request
bin_dir = sys.argv[1]
req = urllib.request.Request(
    "https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=10",
    headers={"User-Agent": "pi-tek-installer"},
)
rels = json.loads(urllib.request.urlopen(req, timeout=20).read().decode())
asset_url = None
for r in rels:
    for a in r.get("assets", []):
        name = a.get("name", "")
        if "bin-ubuntu-x64" in name and (name.endswith(".tar.gz") or name.endswith(".zip")):
            asset_url = a["browser_download_url"]
            break
    if asset_url:
        break
if not asset_url:
    raise RuntimeError("Could not find prebuilt ubuntu-x64 llama.cpp asset")
print("  Fetching:", asset_url)
with tempfile.TemporaryDirectory() as td:
    arc = os.path.join(td, os.path.basename(asset_url))
    urllib.request.urlretrieve(asset_url, arc)
    if arc.endswith(".tar.gz"):
        with tarfile.open(arc, "r:gz") as tf:
            tf.extractall(td)
    else:
        import zipfile
        with zipfile.ZipFile(arc) as zf:
            zf.extractall(td)
    for root, _, files in os.walk(td):
        for fn in files:
            if fn in ("llama-server", "llama-cli") or fn.endswith(".so") or ".so." in fn:
                src = os.path.join(root, fn)
                dst = os.path.join(bin_dir, fn)
                shutil.copy2(src, dst)
                if fn in ("llama-server", "llama-cli"):
                    os.chmod(dst, 0o755)
print("  Installed llama-server & shared libraries into", bin_dir)
PY
else
    echo "[3/4] Checking llama-server..."
    if command -v llama-server >/dev/null 2>&1 || [ -x "${BIN_DIR}/llama-server" ]; then
        echo "  OK: llama-server found."
    else
        echo "  NOTE: llama-server not found yet. Re-run with --install-llamacpp or place llama-server in ~/.local/bin."
    fi
fi

# 5. Optional GGUF model download
if [ "$DO_MODEL" -eq 1 ]; then
    echo "[4/4] Downloading Q4_K_M GGUF model to ${MODEL_DIR}/LFM3-1.7B-Q4_K_M.gguf..."
    curl -fL -C - --retry 3 -o "${MODEL_DIR}/LFM3-1.7B-Q4_K_M.gguf" "$MODEL_URL"
    ls -lh "${MODEL_DIR}/LFM3-1.7B-Q4_K_M.gguf"
else
    echo "[4/4] Skipping model download (pass --download-model or set PI_TEK_MODEL=/path/to/model.gguf)."
fi

# 6. Optional systemd user daemon for 0 MB idle RAM proxy
if [ "$DO_SYSTEMD" -eq 1 ] && command -v systemctl >/dev/null 2>&1; then
    mkdir -p "$SYSTEMD_DIR"
    cp "${REPO_DIR}/systemd/pi-tek-proxy.service.template" "${SYSTEMD_DIR}/pi-tek-proxy.service"
    systemctl --user daemon-reload
    systemctl --user enable --now pi-tek-proxy.service
    echo "[SYSTEMD] Enabled pi-tek-proxy.service (127.0.0.1:18082, 0 MB idle model RAM)."
fi

# 7. Dependency checklist
echo ""
echo "Optional Zero-RAM OS tools check:"
for tool in plocate fd rg gio pi; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf "  [OK]      %s (%s)\n" "$tool" "$(command -v "$tool")"
    else
        printf "  [MISSING] %s\n" "$tool"
    fi
done

echo ""
echo "Installation complete!"
echo "Make sure ~/.local/bin is in your PATH, then run:"
echo "  sys-diag | head -n 6        # Test Layer 2 helper"
echo "  pi-tek                      # Launch offline PC-technician agent"
echo "  pi-tek-ondemand-proxy.py    # Or expose 0-MB-idle OpenAI API on :18082"
