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

# Determine which K3s service is installed on this node.
if systemctl list-unit-files k3s.service --no-legend | grep -q '^k3s.service'; then
    SERVICE="k3s"
elif systemctl list-unit-files k3s-agent.service --no-legend | grep -q '^k3s-agent.service'; then
    SERVICE="k3s-agent"
else
    echo "ERROR: Neither k3s nor k3s-agent service was found."
    exit 1
fi

echo "Using service: ${SERVICE}"

STARTED_BY_SCRIPT=false

cleanup() {
    local exit_code=$?

    if [[ "$STARTED_BY_SCRIPT" == true ]]; then
        echo
        echo "Stopping temporary ${SERVICE} service..."

        if ! systemctl stop "$SERVICE"; then
            echo "WARNING: Could not stop ${SERVICE}."
        fi
    fi

    exit "$exit_code"
}

trap cleanup EXIT

# Start K3s temporarily if it is not already running.
if ! systemctl is-active --quiet "$SERVICE"; then
    echo "Starting ${SERVICE} temporarily..."
    STARTED_BY_SCRIPT=true
    systemctl start "$SERVICE"
else
    echo "${SERVICE} is already running."
fi

# Wait for the container runtime to become available.
echo "Waiting for the container runtime..."

READY=false

for _ in $(seq 1 60); do
    if k3s crictl info >/dev/null 2>&1; then
        READY=true
        break
    fi

    sleep 1
done

if [[ "$READY" != true ]]; then
    echo "ERROR: K3s container runtime did not become ready."
    exit 1
fi

# Pull all required images.
for image in "${IMAGES[@]}"; do
    echo "Pulling ${image}..."
    k3s crictl pull "$image"
done

echo
echo "Kubernetes example images successfully prepared."