#!/usr/bin/env bash
set -euo pipefail

# Install the K3s server on the tabletop cluster master.
# The K3s systemd service is deliberately NOT enabled or started:
# Slurm remains the active workload manager until the mode switcher exists.

MASTER_IP="10.42.0.1"
POD_CIDR="10.43.0.0/16"
SERVICE_CIDR="10.44.0.0/16"
TOKEN_FILE="/etc/rancher/k3s/token"
SHARED_TOKEN_DIR="/shared/.kubernetes"
SHARED_TOKEN_FILE="${SHARED_TOKEN_DIR}/node-token"
CONFIG_DIR="/etc/rancher/k3s"
CONFIG_FILE="${CONFIG_DIR}/config.yaml"

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo."
    exit 1
fi

if [[ "$(hostname -s)" != "master-node" ]]; then
    echo "ERROR: This script must run on master-node."
    exit 1
fi

if [[ "$(dpkg --print-architecture)" != "arm64" ]]; then
    echo "ERROR: This setup expects 64-bit ARM (arm64) Raspberry Pi OS."
    exit 1
fi

if ! command -v systemctl >/dev/null 2>&1; then
    echo "ERROR: systemd is required."
    exit 1
fi

if ! ip -4 addr show dev eth0 | grep -q "${MASTER_IP}/24"; then
    echo "ERROR: eth0 does not have ${MASTER_IP}/24."
    echo "Check the existing master network configuration first."
    exit 1
fi

if [[ ! -d /shared ]]; then
    echo "ERROR: /shared does not exist. Complete the existing master setup first."
    exit 1
fi

if systemctl is-active --quiet k3s; then
    echo "ERROR: K3s is already running. Refusing to modify an active installation."
    exit 1
fi

if ! id admin >/dev/null 2>&1; then
    echo "ERROR: The expected 'admin' account does not exist."
    exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
    apt-get update
    apt-get install -y curl
fi

if ! command -v openssl >/dev/null 2>&1; then
    apt-get update
    apt-get install -y openssl
fi

echo "Preparing K3s server configuration..."
install -d -o root -g root -m 0755 "${CONFIG_DIR}"

# Create a stable cluster token only once. Keep the master copy root-only.
if [[ ! -s "${TOKEN_FILE}" ]]; then
    TOKEN_TMP="$(mktemp)"
    trap 'rm -f "${TOKEN_TMP}"' EXIT
    openssl rand -hex 32 > "${TOKEN_TMP}"
    install -o root -g root -m 0600 "${TOKEN_TMP}" "${TOKEN_FILE}"
    rm -f "${TOKEN_TMP}"
    trap - EXIT
fi

# Agents retrieve this token from the admin-only NFS directory.
install -d -o admin -g admin -m 0700 "${SHARED_TOKEN_DIR}"
install -o admin -g admin -m 0600 "${TOKEN_FILE}" "${SHARED_TOKEN_FILE}"

CONFIG_TMP="$(mktemp)"
cat > "${CONFIG_TMP}" <<EOF
node-ip: "${MASTER_IP}"
advertise-address: "${MASTER_IP}"
flannel-iface: "eth0"
cluster-cidr: "${POD_CIDR}"
service-cidr: "${SERVICE_CIDR}"
cluster-dns: "10.44.0.10"
token-file: "${TOKEN_FILE}"
EOF
install -o root -g root -m 0600 "${CONFIG_TMP}" "${CONFIG_FILE}"
rm -f "${CONFIG_TMP}"

echo "Installing K3s server binaries and systemd unit (without starting/enabling)..."
curl -sfL https://get.k3s.io | \
    INSTALL_K3S_SKIP_ENABLE=true \
    INSTALL_K3S_SKIP_START=true \
    sh -

if [[ ! -x /usr/local/bin/k3s ]] || [[ ! -f /etc/systemd/system/k3s.service ]]; then
    echo "ERROR: K3s installation did not produce the expected binary and service."
    exit 1
fi

if systemctl is-active --quiet k3s; then
    echo "ERROR: K3s unexpectedly started. Stop and investigate before continuing."
    exit 1
fi

echo
echo "K3s server installation prepared successfully."
echo "  Node:       master-node (${MASTER_IP})"
echo "  Pod CIDR:   ${POD_CIDR}"
echo "  Service:    ${SERVICE_CIDR}"
echo "  Config:     ${CONFIG_FILE}"
echo "  Agent token: ${SHARED_TOKEN_FILE}"
echo
echo "K3s is installed but has NOT been enabled or started."
echo "Slurm has not been changed."
