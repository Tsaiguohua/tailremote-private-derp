#!/usr/bin/env bash
set -euo pipefail

# One-click installer for a private Tailscale DERP relay on Ubuntu 22.04/24.04 & Debian 12
# Supports direct IP mode (no domain / no ICP filing required) + anti-leeching (-verify-clients).
# Usage: sudo bash deploy/install-private-derp.sh <PUBLIC_IP> [DERP_PORT=443] [STUN_PORT=3478]

usage() {
  echo "Usage: sudo bash $0 <PUBLIC_IP> [DERP_PORT] [STUN_PORT]"
  echo "Example: sudo bash $0 123.45.67.89 443 3478"
}

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Please run this script as root (use sudo)." >&2
  exit 1
fi

PUBLIC_IP="${1:-}"
DERP_PORT="${2:-443}"
STUN_PORT="${3:-3478}"

if [[ -z "${PUBLIC_IP}" ]]; then
  usage
  exit 1
fi

if ! [[ "${PUBLIC_IP}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
  echo "[ERROR] Invalid IPv4 address: ${PUBLIC_IP}" >&2
  exit 1
fi

IFS='.' read -r -a OCTETS <<< "${PUBLIC_IP}"
for o in "${OCTETS[@]}"; do
  if (( o < 0 || o > 255 )); then
    echo "[ERROR] Invalid IPv4 octet (${o}) in: ${PUBLIC_IP}" >&2
    exit 1
  fi
done

if ! [[ "${DERP_PORT}" =~ ^[0-9]+$ ]] || (( DERP_PORT < 1 || DERP_PORT > 65535 )); then
  echo "[ERROR] Invalid DERP_PORT: ${DERP_PORT}" >&2
  exit 1
fi

if ! [[ "${STUN_PORT}" =~ ^[0-9]+$ ]] || (( STUN_PORT < 1 || STUN_PORT > 65535 )); then
  echo "[ERROR] Invalid STUN_PORT: ${STUN_PORT}" >&2
  exit 1
fi

ARCH_RAW="$(uname -m)"
case "${ARCH_RAW}" in
  x86_64|amd64)
    TS_ARCH="amd64"
    GO_ARCH="amd64"
    ;;
  aarch64|arm64)
    TS_ARCH="arm64"
    GO_ARCH="arm64"
    ;;
  *)
    echo "[ERROR] Unsupported CPU architecture: ${ARCH_RAW}" >&2
    exit 1
    ;;
esac

echo "[1/6] Checking port availability (TCP ${DERP_PORT}, UDP ${STUN_PORT})..."
if ss -tlnp 2>/dev/null | grep -E "[:.]${DERP_PORT}[[:space:]]" | grep -vq "derper"; then
  echo "[ERROR] TCP port ${DERP_PORT} is already in use by another process (e.g. Nginx/Caddy):" >&2
  ss -tlnp | grep -E "[:.]${DERP_PORT}[[:space:]]" >&2 || true
  echo "[HINT] To avoid breaking existing web services, re-run with an unused port, e.g.:" >&2
  echo "       sudo bash $0 ${PUBLIC_IP} 8444 ${STUN_PORT}" >&2
  exit 1
fi

if ss -ulnp 2>/dev/null | grep -E "[:.]${STUN_PORT}[[:space:]]" | grep -vq "derper"; then
  echo "[ERROR] UDP port ${STUN_PORT} is already in use by another process:" >&2
  ss -ulnp | grep -E "[:.]${STUN_PORT}[[:space:]]" >&2 || true
  exit 1
fi

echo "[2/6] Installing base dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl tar ca-certificates openssl python3 iproute2

install_tailscale_static() {
  echo "[INFO] Falling back to official Tailscale static tarball from pkgs.tailscale.com..."
  local tmpdir pkg_name tarball_url
  tmpdir="$(mktemp -d)"
  pkg_name="$(curl -fsSL --max-time 20 "https://pkgs.tailscale.com/stable/?mode=json" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('Tarballs',{}).get('${TS_ARCH}',''))")"
  if [[ -z "${pkg_name}" ]]; then
    rm -rf "${tmpdir}"
    echo "[ERROR] Could not resolve Tailscale static tarball for ${TS_ARCH}." >&2
    exit 1
  fi
  tarball_url="https://pkgs.tailscale.com/stable/${pkg_name}"
  echo "[INFO] Downloading ${tarball_url}..."
  curl -fSL --retry 3 --max-time 180 -o "${tmpdir}/tailscale.tgz" "${tarball_url}"
  tar -xzf "${tmpdir}/tailscale.tgz" -C "${tmpdir}" --strip-components=1
  install -m 0755 "${tmpdir}/tailscale" /usr/bin/tailscale
  install -m 0755 "${tmpdir}/tailscaled" /usr/sbin/tailscaled
  if [[ -f "${tmpdir}/systemd/tailscaled.service" ]]; then
    cp "${tmpdir}/systemd/tailscaled.service" /etc/systemd/system/tailscaled.service
  else
    cat > /etc/systemd/system/tailscaled.service <<'EOF'
[Unit]
Description=Tailscale node agent
After=network-pre.target
Wants=network-pre.target

[Service]
ExecStart=/usr/sbin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=/run/tailscale/tailscaled.sock --port=41641
Restart=on-failure
RuntimeDirectory=tailscale
RuntimeDirectoryMode=0755
StateDirectory=tailscale
StateDirectoryMode=0700

[Install]
WantedBy=multi-user.target
EOF
  fi
  mkdir -p /etc/default /var/lib/tailscale
  if [[ -f "${tmpdir}/systemd/tailscaled.defaults" ]] && [[ ! -f /etc/default/tailscaled ]]; then
    cp "${tmpdir}/systemd/tailscaled.defaults" /etc/default/tailscaled
  fi
  rm -rf "${tmpdir}"
  systemctl daemon-reload
  systemctl enable --now tailscaled
}

echo "[3/6] Installing Tailscale daemon..."
if command -v tailscale >/dev/null 2>&1 && command -v tailscaled >/dev/null 2>&1; then
  echo "[INFO] Tailscale is already installed: $(tailscale version | head -n1)"
  systemctl enable --now tailscaled || true
else
  if curl -fsSL --max-time 15 https://tailscale.com/install.sh -o /tmp/ts-install.sh; then
    if ! timeout 120 bash /tmp/ts-install.sh; then
      echo "[WARN] Official apt install timed out or failed; switching to static tarball..."
      rm -f /etc/apt/sources.list.d/tailscale.list
      install_tailscale_static
    fi
    rm -f /tmp/ts-install.sh
  else
    echo "[WARN] tailscale.com unreachable from this host; switching to static tarball..."
    install_tailscale_static
  fi
fi

echo "[4/6] Installing Go toolchain (if needed) and compiling derper..."
export PATH="/usr/local/go/bin:${PATH}"
if ! command -v go >/dev/null 2>&1; then
  GO_VERSION_STR="$(curl -fsSL --max-time 20 "https://golang.google.cn/VERSION?m=text" | head -n1 | tr -d '[:space:]')"
  if [[ -z "${GO_VERSION_STR}" ]]; then
    GO_VERSION_STR="go1.24.4"
  fi
  GO_TAR="${GO_VERSION_STR}.linux-${GO_ARCH}.tar.gz"
  echo "[INFO] Downloading https://golang.google.cn/dl/${GO_TAR}..."
  curl -fSL --retry 3 --max-time 180 -o "/tmp/${GO_TAR}" "https://golang.google.cn/dl/${GO_TAR}"
  rm -rf /usr/local/go
  tar -C /usr/local -xzf "/tmp/${GO_TAR}"
  rm -f "/tmp/${GO_TAR}"
fi
echo "[INFO] Using Go: $(go version)"

GOBIN=/usr/local/bin GOPROXY="https://goproxy.cn,https://proxy.golang.org,direct" \
  go install tailscale.com/cmd/derper@latest

if [[ ! -x /usr/local/bin/derper ]]; then
  echo "[ERROR] /usr/local/bin/derper not found after build." >&2
  exit 1
fi

echo "[5/6] Configuring tailscale-derper.service..."
mkdir -p /var/lib/tailscale-derp/certs /var/lib/derper
chmod 700 /var/lib/tailscale-derp /var/lib/tailscale-derp/certs

cat > /etc/systemd/system/tailscale-derper.service <<EOF
[Unit]
Description=Private Tailscale DERP Relay (Anti-Leech)
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/derper -hostname=${PUBLIC_IP} -a=:${DERP_PORT} -http-port=-1 -stun -stun-port=${STUN_PORT} -certmode=manual -certdir=/var/lib/tailscale-derp/certs -verify-clients
Restart=always
RestartSec=5
LimitNOFILE=65536
MemoryMax=256M

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now tailscale-derper.service

echo "[6/6] Waiting for self-signed IP certificate and computing SHA-256 pin..."
CERT_FILE="/var/lib/tailscale-derp/certs/${PUBLIC_IP}.crt"
for _ in $(seq 1 15); do
  if [[ -s "${CERT_FILE}" ]]; then
    break
  fi
  sleep 1
done

if [[ ! -s "${CERT_FILE}" ]]; then
  echo "[ERROR] Certificate file ${CERT_FILE} was not generated within 15s." >&2
  journalctl -u tailscale-derper.service -n 25 --no-pager >&2 || true
  exit 1
fi

CERT_SHA256="$(openssl x509 -in "${CERT_FILE}" -outform der | sha256sum | awk '{print $1}')"
CERT_NOT_AFTER="$(openssl x509 -in "${CERT_FILE}" -noout -enddate | sed 's/notAfter=//')"

echo ""
echo "=================================================================="
echo " Private DERP relay is installed and running!"
echo "=================================================================="
echo "Service Status : $(systemctl is-active tailscale-derper.service)"
echo "DERP Listen    : TCP :${DERP_PORT} (HTTPS / TLS)"
echo "STUN Listen    : UDP :${STUN_PORT}"
echo "Cert File      : ${CERT_FILE}"
echo "Cert Expires   : ${CERT_NOT_AFTER} (1-year IP self-signed)"
echo "Anti-Leech     : -verify-clients ENABLED"
echo ""
echo "--- STEP A: Open cloud firewall / security group ---"
echo "  TCP ${DERP_PORT}  (0.0.0.0/0)"
echo "  UDP ${STUN_PORT} (0.0.0.0/0)"
echo ""
echo "--- STEP B: Join this server to your Tailnet (required for -verify-clients) ---"
echo "  sudo tailscale up --accept-dns=false"
echo ""
echo "--- STEP C: Paste this block into Tailscale Admin -> Access Controls (ACL) ---"
cat <<EOF
"derpMap": {
  "OmitDefaultRegions": false,
  "Regions": {
    "900": {
      "RegionID": 900,
      "RegionCode": "custom-derp",
      "RegionName": "Private DERP",
      "Nodes": [
        {
          "Name": "900a",
          "RegionID": 900,
          "HostName": "${PUBLIC_IP}",
          "DERPPort": ${DERP_PORT},
          "STUNPort": ${STUN_PORT},
          "CertName": "sha256-raw:${CERT_SHA256}"
        }
      ]
    }
  }
}
EOF
echo "=================================================================="
