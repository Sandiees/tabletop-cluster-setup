#!/usr/bin/env bash
set -Eeuo pipefail

# Configuration
REMOTE_USER="admin"

# Compute node hostnames
COMPUTE_NODES=(
    compute-node-01.local
    compute-node-02.local
    compute-node-03.local
    compute-node-04.local
)

echo "======================================"
echo " Rebooting compute nodes"
echo "======================================"

for NODE in "${COMPUTE_NODES[@]}"; do
    echo
    echo "Rebooting $NODE..."

    if sudo -u "$REMOTE_USER" ssh -o ConnectTimeout=5 \
           -o BatchMode=yes \
           "${REMOTE_USER}@${NODE}" \
           "sudo reboot"; then
        echo "Reboot command sent to $NODE."
    else
        echo "WARNING: Failed to send reboot command to $NODE."
    fi
done

echo
echo "======================================"
echo " Reboot commands completed"
echo "======================================"