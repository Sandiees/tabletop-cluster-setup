
#!/usr/bin/env bash
set -Eeuo pipefail

# Keep kubectl aligned with the Kubernetes version bundled in K3s.
KUBECTL_VERSION="v1.37.2"
INSTALL_PATH="/usr/local/bin/kubectl"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Run this script as root."
    exit 1
fi

case "$(dpkg --print-architecture)" in
    arm64)
        KUBECTL_ARCH="arm64"
        ;;
    amd64)
        KUBECTL_ARCH="amd64"
        ;;
    *)
        echo "ERROR: Unsupported architecture."
        exit 1
        ;;
esac

DOWNLOAD_DIR="$(mktemp -d)"
trap 'rm -rf "$DOWNLOAD_DIR"' EXIT

BASE_URL="https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${KUBECTL_ARCH}"

echo "Downloading kubectl ${KUBECTL_VERSION} (${KUBECTL_ARCH})..."

curl --fail --location --silent --show-error \
    "${BASE_URL}/kubectl" \
    -o "${DOWNLOAD_DIR}/kubectl"

curl --fail --location --silent --show-error \
    "${BASE_URL}/kubectl.sha256" \
    -o "${DOWNLOAD_DIR}/kubectl.sha256"

echo "Verifying kubectl checksum..."

(
    cd "$DOWNLOAD_DIR"
    echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
)

echo "Installing standalone kubectl..."

# Remove the K3s-created symlink, if one exists.
rm -f "$INSTALL_PATH"

install -o root -g root -m 0755 \
    "${DOWNLOAD_DIR}/kubectl" \
    "$INSTALL_PATH"

echo "Installed kubectl:"
"$INSTALL_PATH" version --client
