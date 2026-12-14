#!/usr/bin/env bash
set -euo pipefail

# Renew the 1-year self-signed IP certificate for tailscale-derper.service.
# Usage: sudo bash deploy/renew-derp-cert.sh [PUBLIC_IP]

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Please run this script as root (use sudo)." >&2
  exit 1
fi

CERT_DIR="/var/lib/tailscale-derp/certs"
PUBLIC_IP="${1:-}"

if [[ -z "${PUBLIC_IP}" ]] && [[ -f /etc/systemd/system/tailscale-derper.service ]]; then
  PUBLIC_IP="$(grep -oE -- '-hostname=[^ ]+' /etc/systemd/system/tailscale-derper.service | head -n1 | cut -d= -f2 || true)"
fi

if [[ -z "${PUBLIC_IP}" ]]; then
  echo "[ERROR] Could not determine PUBLIC_IP automatically. Pass it explicitly:" >&2
  echo "        sudo bash $0 <PUBLIC_IP>" >&2
  exit 1
fi

CERT_FILE="${CERT_DIR}/${PUBLIC_IP}.crt"
KEY_FILE="${CERT_DIR}/${PUBLIC_IP}.key"

if [[ -f "${CERT_FILE}" || -f "${KEY_FILE}" ]]; then
  BACKUP_DIR="${CERT_DIR}/backup-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "${BACKUP_DIR}"
  [[ -f "${CERT_FILE}" ]] && mv "${CERT_FILE}" "${BACKUP_DIR}/"
  [[ -f "${KEY_FILE}" ]] && mv "${KEY_FILE}" "${BACKUP_DIR}/"
  echo "[INFO] Backed up old cert/key to ${BACKUP_DIR}"
fi

echo "[INFO] Restarting tailscale-derper.service to generate a fresh 1-year certificate..."
systemctl restart tailscale-derper.service

for _ in $(seq 1 15); do
  if [[ -s "${CERT_FILE}" ]]; then
    break
  fi
  sleep 1
done

if [[ ! -s "${CERT_FILE}" ]]; then
  echo "[ERROR] New certificate was not generated at ${CERT_FILE}" >&2
  journalctl -u tailscale-derper.service -n 20 --no-pager >&2 || true
  exit 1
fi

NEW_SHA256="$(openssl x509 -in "${CERT_FILE}" -outform der | sha256sum | awk '{print $1}')"
NEW_END="$(openssl x509 -in "${CERT_FILE}" -noout -enddate | sed 's/notAfter=//')"

echo ""
echo "Certificate renewed successfully!"
echo "New Cert Expires : ${NEW_END}"
echo "Update your Tailscale ACL CertName field to:"
echo "  \"CertName\": \"sha256-raw:${NEW_SHA256}\""
