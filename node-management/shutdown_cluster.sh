#!/usr/bin/env bash
set -Eeuo pipefail

# Configuration
REMOTE_USER="admin"

# Compute node hostnames
COMPUTE_NODES=(
    compute-node-01
    compute-node-02
    compute-node-03
    compute-node-04
)

# Verify that the script runs on the master node
MASTER_HOSTNAME="master-node"
CURRENT_HOSTNAME="$(hostname)"

if [[ "$CURRENT_HOSTNAME" != "$MASTER_HOSTNAME" ]]; then
    echo "ERROR: This script must be run on $MASTER_HOSTNAME."
    exit 1
fi

echo "======================================"
echo " Shutting down the cluster"
echo "======================================"

# Shut down compute nodes first
for NODE in "${COMPUTE_NODES[@]}"; do
    echo
    echo "Shutting down $NODE..."

    if sudo -u "$REMOTE_USER" ssh \
           -o ConnectTimeout=5 \
           -o BatchMode=yes \
           "${REMOTE_USER}@${NODE}" \
           "sudo shutdown -h now"; then
        echo "Shutdown command sent to $NODE."
    else
        echo "WARNING: Failed to send shutdown command to $NODE."
    fi
done

# Allow compute nodes to receive their shutdown commands
echo
echo "Waiting 10 seconds before shutting down master..."
sleep 10

# Shut down master last
echo
echo "Shutting down master node..."

sudo shutdown -h now