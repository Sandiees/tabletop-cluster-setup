#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "======================================"
echo " Starting master-node configuration"
echo "======================================"

echo "Installing common packages..."
bash "$SCRIPT_DIR/../common/install_packages.sh"

echo "======================================"
echo "Enabling memory cgroups..."
bash "$SCRIPT_DIR/../common/enable_memory_cgroups.sh"

echo "======================================"
echo "Configuring hostnames..."
bash "$SCRIPT_DIR/../common/configure_hosts.sh"

echo "======================================"
echo "Configuring network sharing..."
bash "$SCRIPT_DIR/configure_network_sharing.sh"

echo "======================================"
echo "Configuring time synchronization..."
bash "$SCRIPT_DIR/configure_time_sync.sh"

echo "======================================"
echo "Configuring student Wi-Fi access point..."
bash "$SCRIPT_DIR/configure_wifi_ap.sh"

echo "======================================"
echo "Configuring NFS..."
bash "$SCRIPT_DIR/configure_nfs.sh"

echo "======================================"
echo "Configuring Lmod..."
bash "$SCRIPT_DIR/configure_lmod.sh"

echo "======================================"
echo "Installing modulefiles..."
bash "$SCRIPT_DIR/install_modulefiles.sh"

echo "======================================"
echo "Configuring Munge..."
bash "$SCRIPT_DIR/configure_munge.sh"

echo "======================================"
echo "Configuring Slurm controller..."
bash "$SCRIPT_DIR/configure_slurm.sh"

echo "======================================"
echo "Configuring Kubernetes..."
bash "$SCRIPT_DIR/../kubernetes/install_server.sh"
echo "Installing standalone kubectl..."
bash "$SCRIPT_DIR/../kubernetes/install_kubectl.sh"

echo "======================================"
echo "Installing Prometheus..."
bash "$SCRIPT_DIR/install_prometheus.sh"

echo "======================================"
echo "Installing Grafana..."
bash "$SCRIPT_DIR/install_grafana.sh"

echo "======================================"
echo "Installing Slurm examples..."
bash "$SCRIPT_DIR/install_slurm_examples.sh"

echo "======================================"
echo "Installing Kubernetes examples..."
bash "$SCRIPT_DIR/install_kubernetes_examples.sh"
bash "$SCRIPT_DIR/../kubernetes/prepare_images.sh"

echo "======================================"
echo "Installing cluster mode switcher..."
install -o root -g root -m 0755 \
    "$SCRIPT_DIR/cluster-mode" \
    /usr/local/sbin/cluster-mode

echo "======================================"
echo " Master-node configuration complete"
echo "======================================"