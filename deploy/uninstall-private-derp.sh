#!/usr/bin/env bash
set -euo pipefail

# Cleanly uninstall tailscale-derper without touching Nginx, web sites, or tailscaled.
# Usage: sudo bash deploy/uninstall-private-derp.sh [--purge-certs]

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Please run this script as root (use sudo)." >&2
  exit 1
fi

PURGE_CERTS="${1:-}"

if systemctl list-unit-files | grep -q '^tailscale-derper\.service'; then
  echo "[1/3] Stopping and disabling tailscale-derper.service..."
  systemctl stop tailscale-derper.service || true
  systemctl disable tailscale-derper.service || true
  rm -f /etc/systemd/system/tailscale-derper.service
  systemctl daemon-reload
else
  echo "[1/3] tailscale-derper.service not found; skipping."
fi

if [[ -f /usr/local/bin/derper ]]; then
  echo "[2/3] Removing /usr/local/bin/derper..."
  rm -f /usr/local/bin/derper
else
  echo "[2/3] /usr/local/bin/derper not found; skipping."
fi

if [[ "${PURGE_CERTS}" == "--purge-certs" ]]; then
  echo "[3/3] Removing /var/lib/tailscale-derp and /var/lib/derper..."
  rm -rf /var/lib/tailscale-derp /var/lib/derper
else
  echo "[3/3] Preserved /var/lib/tailscale-derp (pass --purge-certs to delete certs)."
fi

echo "Done. Existing web services and tailscaled were left untouched."
