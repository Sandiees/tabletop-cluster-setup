#!/usr/bin/env bash
set -euo pipefail

# Install a K3s agent on one of the existing compute nodes.
# The K3s systemd service is deliberately NOT enabled or started.

MASTER_IP="10.42.0.1"
TOKEN_SOURCE="/shared/.kubernetes/node-token"
CONFIG_DIR="/etc/rancher/k3s"
TOKEN_FILE="${CONFIG_DIR}/token"
CONFIG_FILE="${CONFIG_DIR}/config.yaml"

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo."
    exit 1
fi

if [[ "$(dpkg --print-architecture)" != "arm64" ]]; then
    echo "ERROR: This setup expects 64-bit ARM (arm64) Raspberry Pi OS."
    exit 1
fi

case "$(hostname -s)" in
    compute-node-01) NODE_IP="10.42.0.2" ;;
    compute-node-02) NODE_IP="10.42.0.3" ;;
    compute-node-03) NODE_IP="10.42.0.4" ;;
    compute-node-04) NODE_IP="10.42.0.5" ;;
    *)
        echo "ERROR: Unknown compute node: $(hostname -s)"
        exit 1
        ;;
esac

if ! mountpoint -q /shared; then
    echo "ERROR: /shared is not mounted."
    echo "Complete the existing compute-node setup and NFS mount first."
    exit 1
fi

if [[ ! -s "${TOKEN_SOURCE}" ]]; then
    echo "ERROR: K3s join token not found: ${TOKEN_SOURCE}"
    echo "Install the K3s server on master-node first."
    exit 1
fi

if systemctl is-active --quiet k3s-agent; then
    echo "ERROR: K3s agent is already running. Refusing to modify an active installation."
    exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
    apt-get update
    apt-get install -y curl
fi

echo "Preparing K3s agent configuration for $(hostname -s)..."
# The shared token directory is owned by admin and exported with
# NFS root_squash. Read the token as admin, not as root.
if ! id admin >/dev/null 2>&1; then
    echo "ERROR: The expected 'admin' account does not exist." >&2
    exit 1
fi

if ! runuser -u admin -- test -s "${TOKEN_SOURCE}"; then
    echo "ERROR: Cannot read the K3s join token at ${TOKEN_SOURCE} as admin." >&2
    echo "Check that the master installer has run and /shared is mounted." >&2
    exit 1
fi

# Copy the token to a local temporary file as admin, then install it
# locally with root ownership. The temporary file is not on NFS.
TOKEN_TMP="$(mktemp)"
trap 'rm -f "${TOKEN_TMP}"' EXIT

runuser -u admin -- cat "${TOKEN_SOURCE}" > "${TOKEN_TMP}"
install -o root -g root -m 0600 "${TOKEN_TMP}" "${TOKEN_FILE}"

rm -f "${TOKEN_TMP}"
trap - EXIT

CONFIG_TMP="$(mktemp)"
cat > "${CONFIG_TMP}" <<EOF
server: "https://${MASTER_IP}:6443"
node-ip: "${NODE_IP}"
flannel-iface: "eth0"
token-file: "${TOKEN_FILE}"
EOF
install -o root -g root -m 0600 "${CONFIG_TMP}" "${CONFIG_FILE}"
rm -f "${CONFIG_TMP}"

echo "Installing K3s agent binaries and systemd unit (without starting/enabling)..."
curl -sfL https://get.k3s.io | \
    INSTALL_K3S_EXEC=agent \
    INSTALL_K3S_SKIP_ENABLE=true \
    INSTALL_K3S_SKIP_START=true \
    sh -

if [[ ! -x /usr/local/bin/k3s ]] || [[ ! -f /etc/systemd/system/k3s-agent.service ]]; then
    echo "ERROR: K3s agent installation did not produce the expected binary and service."
    exit 1
fi

if systemctl is-active --quiet k3s-agent; then
    echo "ERROR: K3s agent unexpectedly started. Stop and investigate before continuing."
    exit 1
fi

echo
echo "K3s agent installation prepared successfully."
echo "  Node:   $(hostname -s)"
echo "  IP:     ${NODE_IP}"
echo "  Server: https://${MASTER_IP}:6443"
echo "  Config: ${CONFIG_FILE}"
echo
echo "K3s is installed but has NOT been enabled or started."
echo "Slurm has not been changed."
