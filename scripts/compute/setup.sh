#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [[ "$EUID" -ne 0 ]]; then
    echo "Please run this script with sudo."
    exit 1
fi

echo "======================================"
echo " Configuring compute node: $(hostname)"
echo "======================================"

# Install common software
bash "$REPO_DIR/scripts/common/install_packages.sh"

# Configure cluster hostname resolution.
bash "$REPO_DIR/scripts/common/configure_hosts.sh"

# Enable memory cgroups required by K3s
bash "$REPO_DIR/scripts/common/enable_memory_cgroups.sh"

bash "$SCRIPT_DIR/configure_network.sh"

# Configure time synchronization with the master.
bash "$SCRIPT_DIR/configure_time_sync.sh"

# Mount the shared filesystem
bash "$SCRIPT_DIR/configure_shared_storage.sh"
bash "$SCRIPT_DIR/configure_home_storage.sh"

bash "$SCRIPT_DIR/configure_ssh.sh"

# Configure Munge authentication
bash "$SCRIPT_DIR/configure_munge.sh"

# Install the shared Slurm configuration
bash "$SCRIPT_DIR/configure_slurm.sh"

# Install Kubernetes
bash "$SCRIPT_DIR/../kubernetes/install_agent.sh"
bash "$SCRIPT_DIR/../kubernetes/install_kubectl.sh"
bash "$SCRIPT_DIR/../kubernetes/prepare_images.sh"

# Configure Lmod and the shared module path
bash "$SCRIPT_DIR/configure_lmod.sh"

# Install and configure Node Exporter
bash "$SCRIPT_DIR/install_node_exporter.sh"

echo
echo "Compute-node setup completed."
echo "A reboot may be required before all services are fully operational."