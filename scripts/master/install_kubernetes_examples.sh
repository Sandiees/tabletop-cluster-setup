#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

SOURCE_DIR="$REPO_DIR/examples/kubernetes"
DEST_DIR="/shared/examples/kubernetes"

echo "Installing Kubernetes examples..."

if [[ ! -d "$SOURCE_DIR" ]]; then
    echo "ERROR: Examples directory not found: $SOURCE_DIR"
    exit 1
fi

install -d -o root -g root -m 0755 "$DEST_DIR"

cp -a "$SOURCE_DIR/." "$DEST_DIR/"

find "$DEST_DIR" -type d -exec chmod 0755 {} \;
find "$DEST_DIR" -type f -exec chmod 0644 {} \;

chown -R root:root "$DEST_DIR"

echo "Kubernetes examples installed in $DEST_DIR"