
#!/bin/bash
set -euo pipefail

CLUSTER_INTERFACE="eth0"
MASTER_IP="10.42.0.1"
CLUSTER_NETWORK="10.42.0.0/24"

CHRONY_CONFIG="/etc/chrony/chrony.conf"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Please run this script as root."
    exit 1
fi

echo "Configuring Chrony time synchronization on master..."

# Ensure the cluster network is configured.
if ! ip -4 addr show dev "$CLUSTER_INTERFACE" |
    grep -q "$MASTER_IP/24"; then
    echo "ERROR: Master does not have $MASTER_IP/24 on $CLUSTER_INTERFACE."
    exit 1
fi

# Install Chrony.
apt-get update
apt-get install -y chrony

# Disable systemd-timesyncd to avoid competing time services.
if systemctl list-unit-files systemd-timesyncd.service \
    --no-legend 2>/dev/null | grep -q systemd-timesyncd; then
    systemctl disable --now systemd-timesyncd.service || true
fi

# Back up the existing configuration once.
if [[ -f "$CHRONY_CONFIG" && ! -f "${CHRONY_CONFIG}.bak" ]]; then
    cp -a "$CHRONY_CONFIG" "${CHRONY_CONFIG}.bak"
fi

# Configure the master as both an NTP client and server.
cat > "$CHRONY_CONFIG" <<EOF
# Master node: internet time synchronization.
pool 2.debian.pool.ntp.org iburst

# Allow clients on the cluster network.
allow ${CLUSTER_NETWORK}

# Listen for NTP requests only on the cluster interface.
bindaddress ${MASTER_IP}

# Continue providing time when external sources are unavailable.
local stratum 10

# Correct large clock differences during initial synchronization.
makestep 1.0 3

# Synchronize the hardware clock when available.
rtcsync

# Store clock drift information.
driftfile /var/lib/chrony/chrony.drift

# Logging.
logdir /var/log/chrony
EOF

chmod 0644 "$CHRONY_CONFIG"
chown root:root "$CHRONY_CONFIG"

# Enable and restart Chrony.
systemctl enable chrony.service
systemctl restart chrony.service

# Verify that Chrony is running.
if ! systemctl is-active --quiet chrony.service; then
    echo "ERROR: Chrony failed to start."
    systemctl status chrony.service --no-pager
    exit 1
fi

echo
echo "Master time synchronization configured successfully."
echo "NTP server address: $MASTER_IP"
echo "Allowed network: $CLUSTER_NETWORK"
echo
chronyc tracking
