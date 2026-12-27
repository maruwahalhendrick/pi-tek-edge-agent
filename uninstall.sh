#!/usr/bin/env bash
set -euo pipefail

# Clean uninstaller for pi-tek-edge-agent (leaves your GGUF models intact by default).

REAL_HOME="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || echo "$HOME")"
echo "[pi-tek] Stopping systemd user service if active..."
if [ "$HOME" = "$REAL_HOME" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now pi-tek-proxy.service 2>/dev/null || true
    rm -f "$HOME/.config/systemd/user/pi-tek-proxy.service"
    systemctl --user daemon-reload 2>/dev/null || true
fi

echo "[pi-tek] Removing CLI helpers from ~/.local/bin..."
for f in pi-tek pi-tek-ondemand-proxy.py sys-diag find-file safe-trash disk-top calc-bisnis; do
    rm -f "$HOME/.local/bin/$f"
done

echo "[pi-tek] Removing agent profile ~/.pi/agent-tek..."
rm -rf "$HOME/.pi/agent-tek"

echo "[pi-tek] Done! Note: downloaded GGUF models under ~/models/pi-tek/ were preserved."
echo "         Remove manually if desired: rm -rf ~/models/pi-tek"
