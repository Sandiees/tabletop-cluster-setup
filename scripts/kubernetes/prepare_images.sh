#!/usr/bin/env bash
set -euo pipefail

# Preload all container images used by the Kubernetes examples.
# Run locally on each node after K3s has been installed.

IMAGES=(
    busybox:1.36.1
    python:3.12-alpine
    nginx:stable-alpine
)

echo "Preparing Kubernetes container images..."

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Please run this script with sudo."
    exit 1
fi

if ! command -v k3s >/dev/null 2>&1; then
    echo "ERROR: K3s is not installed."
    exit 1
fi

for image in "${IMAGES[@]}"; do
    echo "Pulling ${image}..."
    k3s crictl pull "$image"
done

echo
echo "Kubernetes example images successfully prepared."