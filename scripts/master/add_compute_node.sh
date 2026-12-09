
#!/bin/bash
set -euo pipefail

MASTER_IP="10.42.0.1"
REMOTE_USER="admin"
REMOTE_REPO="/opt/tabletop-cluster-setup"
SSH_PORT=22
DISCOVERY_TIMEOUT=180
RECONNECT_TIMEOUT=180
REBOOT_TIMEOUT=300
REBOOT_DISCONNECT_TIMEOUT=60

if [[ $EUID -ne 0 ]]; then
    echo "Please run with sudo."
    exit 1
fi

if [[ $# -ne 1 ]]; then
    echo "Usage: sudo $0 compute-node-01"
    exit 1
fi

NODE="$1"

case "$NODE" in
    compute-node-01) NODE_IP="10.42.0.2" ;;
    compute-node-02) NODE_IP="10.42.0.3" ;;
    compute-node-03) NODE_IP="10.42.0.4" ;;
    compute-node-04) NODE_IP="10.42.0.5" ;;
    *)
        echo "Unknown compute node: $NODE"
        exit 1
        ;;
esac

# Use the SSH identity belonging to the user who invoked sudo.
SSH_USER="${SUDO_USER:-admin}"
SSH_HOME="$(getent passwd "$SSH_USER" | cut -d: -f6)"
SSH_KEY="$SSH_HOME/.ssh/id_ed25519"
KNOWN_HOSTS="$SSH_HOME/.ssh/known_hosts"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MUNGE_KEY="/etc/munge/munge.key"

if [[ ! -f "$SSH_KEY" ]]; then
    echo "SSH private key not found: $SSH_KEY"
    exit 1
fi

if [[ ! -f "$MUNGE_KEY" ]]; then
    echo "Master Munge key not found: $MUNGE_KEY"
    exit 1
fi

if [[ ! -f "$REPO_DIR/scripts/compute/setup.sh" ]]; then
    echo "Compute setup script not found in $REPO_DIR"
    exit 1
fi

if ! command -v rsync >/dev/null; then
    echo "Please install rsync on the master."
    exit 1
fi

SSH_OPTIONS=(
    -i "$SSH_KEY"
    -p "$SSH_PORT"
    -o BatchMode=yes
    -o ConnectTimeout=5
    -o StrictHostKeyChecking=accept-new
    -o UserKnownHostsFile="$KNOWN_HOSTS"
)

ssh_admin() {
    runuser -u "$SSH_USER" -- \
        ssh "${SSH_OPTIONS[@]}" "$REMOTE_USER@$1" "${@:2}"
}

echo "======================================"
echo " Adding compute node: $NODE"
echo " Permanent IP: $NODE_IP"
echo "======================================"

# ------------------------------------------------
# 1. Discover the node using its temporary DHCP IP
# ------------------------------------------------

echo "Waiting for $NODE.local..."

DISCOVERY_IP=""
DEADLINE=$((SECONDS + DISCOVERY_TIMEOUT))

while (( SECONDS < DEADLINE )); do
    DISCOVERY_IP="$(
        getent ahostsv4 "$NODE.local" 2>/dev/null |
        awk 'NR == 1 {print $1}'
    )"

    if [[ -n "$DISCOVERY_IP" ]] &&
       ssh_admin "$DISCOVERY_IP" true >/dev/null 2>&1; then
        break
    fi

    DISCOVERY_IP=""
    sleep 3
done

if [[ -z "$DISCOVERY_IP" ]]; then
    echo "Could not discover $NODE or connect using SSH."
    echo "Check its hostname, SSH configuration and network connection."
    exit 1
fi

echo "Found $NODE at $DISCOVERY_IP."

# ------------------------------------------------
# 2. Configure its permanent static IP
# ------------------------------------------------

echo "Configuring static IP $NODE_IP..."

# Save the static configuration first.
# Schedule activation separately so the SSH session can exit
# before NetworkManager interrupts the existing connection.

ssh_admin "$DISCOVERY_IP" \
    "sudo -n bash -s -- '$NODE_IP' '$MASTER_IP'" <<'REMOTE'
set -euo pipefail

NODE_IP="$1"
MASTER_IP="$2"

if ! command -v nmcli >/dev/null; then
    echo "NetworkManager (nmcli) is not installed."
    exit 1
fi

CONNECTION="$(
    nmcli -t -f NAME,DEVICE connection show --active |
    awk -F: '$NF == "eth0" {
        sub(/:eth0$/, "")
        print
        exit
    }'
)"

if [[ -z "$CONNECTION" ]]; then
    echo "No active NetworkManager connection found for eth0."
    nmcli device status
    exit 1
fi

nmcli connection modify "$CONNECTION" \
    connection.interface-name eth0 \
    connection.autoconnect yes \
    ipv4.method manual \
    ipv4.addresses "$NODE_IP/24" \
    ipv4.gateway "$MASTER_IP" \
    ipv4.dns "$MASTER_IP" \
    ipv6.method disabled

echo "Static configuration saved."

# Activate the connection after this SSH command has returned.
systemd-run \
    --on-active=2s \
    --collect \
    /usr/bin/nmcli connection up "$CONNECTION"

echo "Network reconfiguration scheduled."
REMOTE

# ------------------------------------------------
# 3. Reconnect using the permanent IP
# ------------------------------------------------

echo "Waiting for SSH at $NODE_IP..."

CONNECTED=0
DEADLINE=$((SECONDS + RECONNECT_TIMEOUT))

while (( SECONDS < DEADLINE )); do
    if ssh_admin "$NODE_IP" true >/dev/null 2>&1; then
        CONNECTED=1
        break
    fi

    sleep 3
done

if [[ "$CONNECTED" -ne 1 ]]; then
    echo "Could not reconnect to $NODE at $NODE_IP."
    echo "Stopping before software installation."
    exit 1
fi

echo "Static IP connection verified."

# ------------------------------------------------
# 4. Prepare a staging directory outside /home
# ------------------------------------------------

echo "Preparing remote repository directory..."

ssh_admin "$NODE_IP" \
    "sudo -n install -d -o admin -g admin -m 0755 '$REMOTE_REPO'"

# ------------------------------------------------
# 5. Copy repository to the compute node
# ------------------------------------------------

echo "Copying repository..."

runuser -u "$SSH_USER" -- rsync -az \
    --delete \
    --exclude='.git/' \
    --exclude='__pycache__/' \
    -e "ssh -i $SSH_KEY -p $SSH_PORT -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$KNOWN_HOSTS" \
    "$REPO_DIR/" \
    "$REMOTE_USER@$NODE_IP:$REMOTE_REPO/"


# ------------------------------------------------
# Configure memory cgroups and reboot if needed
# ------------------------------------------------

echo "Checking memory cgroup configuration..."

CGROUP_STATUS="$(
    ssh_admin "$NODE_IP" "sudo -n bash -s" <<'REMOTE'
set -euo pipefail

CMDLINE_FILE=""

if [[ -f /boot/firmware/cmdline.txt ]]; then
    CMDLINE_FILE="/boot/firmware/cmdline.txt"
elif [[ -f /boot/cmdline.txt ]]; then
    CMDLINE_FILE="/boot/cmdline.txt"
else
    echo "ERROR: Could not find kernel cmdline.txt." >&2
    exit 1
fi

CMDLINE="$(cat "$CMDLINE_FILE")"
UPDATED=false

for PARAM in cgroup_memory=1 cgroup_enable=memory; do
    if ! grep -qw "$PARAM" <<< "$CMDLINE"; then
        CMDLINE+=" $PARAM"
        UPDATED=true
    fi
done

if [[ "$UPDATED" == true ]]; then
    echo "Adding memory cgroup parameters..."

    printf '%s\n' "$CMDLINE" |
        tee "$CMDLINE_FILE" >/dev/null
fi

# Check whether the required parameters are active
# in the currently running kernel.
if ! grep -qw cgroup_memory=1 /proc/cmdline ||
   ! grep -qw cgroup_enable=memory /proc/cmdline; then

    echo "REBOOT_REQUIRED"
    systemd-run --on-active=5s --collect \
        /usr/bin/systemctl reboot
    exit 0
fi

# Parameters are active. Verify the memory controller.
if [[ ! -f /sys/fs/cgroup/cgroup.controllers ]] ||
   ! grep -qw memory /sys/fs/cgroup/cgroup.controllers; then
    echo "ERROR: Memory cgroup controller is unavailable."
    echo "Kernel parameters are active, but memory is not enabled."
    exit 1
fi

echo "READY"
REMOTE
)"

if [[ "$CGROUP_STATUS" == *"REBOOT_REQUIRED"* ]]; then

    echo "Compute node requires a reboot."
    echo "Waiting for SSH to disconnect..."

    DISCONNECTED=0
    DEADLINE=$((SECONDS + REBOOT_DISCONNECT_TIMEOUT))

    while (( SECONDS < DEADLINE )); do
        if ! ssh_admin "$NODE_IP" true >/dev/null 2>&1; then
            DISCONNECTED=1
            break
        fi

        sleep 2
    done

    if [[ "$DISCONNECTED" -ne 1 ]]; then
        echo "ERROR: Compute node did not disconnect."
        exit 1
    fi

    echo "Compute node is rebooting."
    echo "Waiting for it to become available..."

    CONNECTED=0
    DEADLINE=$((SECONDS + REBOOT_TIMEOUT))

    while (( SECONDS < DEADLINE )); do
        if ssh_admin "$NODE_IP" true >/dev/null 2>&1; then
            CONNECTED=1
            break
        fi

        sleep 3
    done

    if [[ "$CONNECTED" -ne 1 ]]; then
        echo "ERROR: Compute node did not return after reboot."
        exit 1
    fi

    echo "Compute node is back online."

    # Verify that memory cgroups are now available.
    ssh_admin "$NODE_IP" \
        "grep -qw memory /sys/fs/cgroup/cgroup.controllers"

    echo "Memory cgroups successfully enabled."

elif [[ "$CGROUP_STATUS" == *"READY"* ]]; then

    echo "Memory cgroups are already configured and enabled."

else
    echo "ERROR: Unexpected cgroup configuration response:"
    echo "$CGROUP_STATUS"
    exit 1
fi


# ------------------------------------------------
# 6. Install packages
# ------------------------------------------------

echo "Installing required packages..."

ssh_admin "$NODE_IP" \
    "sudo -n bash '$REMOTE_REPO/scripts/common/install_packages.sh'"

# ------------------------------------------------
# Configure hosts
# ------------------------------------------------

ssh_admin "$NODE_IP" \
    "sudo -n bash '$REMOTE_REPO/scripts/common/configure_hosts.sh'"

# ------------------------------------------------
# 7. Distribute the master's Munge key
# ------------------------------------------------

echo "Distributing Munge key..."

TEMP_KEY="$(mktemp)"
trap 'rm -f "$TEMP_KEY"' EXIT

install -o "$SSH_USER" -g "$(id -gn "$SSH_USER")" \
    -m 0600 "$MUNGE_KEY" "$TEMP_KEY"

SCP_OPTIONS=(
    -i "$SSH_KEY"
    -P "$SSH_PORT"
    -o BatchMode=yes
    -o ConnectTimeout=5
    -o StrictHostKeyChecking=accept-new
    -o UserKnownHostsFile="$KNOWN_HOSTS"
)

runuser -u "$SSH_USER" -- \
    scp "${SCP_OPTIONS[@]}" "$TEMP_KEY" \
    "$REMOTE_USER@$NODE_IP:/tmp/munge.key"

ssh_admin "$NODE_IP" \
    "sudo -n install -o munge -g munge -m 0400 /tmp/munge.key /etc/munge/munge.key && \
     rm -f /tmp/munge.key"

rm -f "$TEMP_KEY"
trap - EXIT

# ------------------------------------------------
# 8. Run the existing compute setup
# ------------------------------------------------

echo "Running compute-node setup..."

echo "Temporarily starting Kubernetes on master..."
sudo systemctl start k3s
# Wait until the Kubernetes API is ready.
until sudo k3s kubectl get nodes >/dev/null 2>&1; do
    sleep 2
done
echo "Kubernetes server is ready."

ssh_admin "$NODE_IP" \
    "sudo -n bash '$REMOTE_REPO/scripts/compute/setup.sh'"

echo "Stopping temporary Kubernetes service on master..."
sudo systemctl stop k3s

# ------------------------------------------------
# 9. Verify the node
# ------------------------------------------------

echo
echo "Checking node services..."

ssh_admin "$NODE_IP" \
    "systemctl is-active munge && \
     systemctl is-enabled slurmd && \
     mountpoint -q /shared && \
     mountpoint -q /home"

echo
echo "======================================"
echo " Compute node setup completed!"
echo " Node: $NODE"
echo " IP:   $NODE_IP"
echo "======================================"
