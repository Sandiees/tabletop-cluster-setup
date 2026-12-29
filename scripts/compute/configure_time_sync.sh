
#!/bin/bash
set -euo pipefail

MASTER_IP="10.42.0.1"
CHRONY_CONFIG="/etc/chrony/chrony.conf"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Please run this script as root."
    exit 1
fi

echo "Configuring Chrony time synchronization on $(hostname)..."

# Verify that the master is reachable.
if ! ping -c 1 -W 3 "$MASTER_IP" >/dev/null 2>&1; then
    echo "ERROR: Cannot reach master at $MASTER_IP."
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

# Configure the compute node to use only the master.
cat > "$CHRONY_CONFIG" <<EOF
# Use the master node as the only time source.
server ${MASTER_IP} iburst prefer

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

if ! systemctl is-active --quiet chrony.service; then
    echo "ERROR: Chrony failed to start."
    systemctl status chrony.service --no-pager
    exit 1
fi

echo
echo "Compute-node time synchronization configured successfully."
echo "Time source: $MASTER_IP"
echo
chronyc sources
