#!/usr/bin/env bash
set -Eeuo pipefail

# Configuration
REMOTE_USER="admin"

REMOTE_DIR="/root/cluster-admin/user-management"
REMOTE_SCRIPT="$REMOTE_DIR/create_users.py"
REMOTE_CSV="$REMOTE_DIR/students.csv"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

LOCAL_SCRIPT="$SCRIPT_DIR/create_users.py"
LOCAL_CSV="/root/cluster-admin/user-management/students.csv"

# Add all compute nodes here
COMPUTE_NODES=(
    "compute-node-01"
    "compute-node-02"
    "compute-node-03"
    "compute-node-04"
)

# Check local files
if [[ ! -f "$LOCAL_SCRIPT" ]]; then
    echo "ERROR: Account creation script not found."
    exit 1
fi

if [[ ! -f "$LOCAL_CSV" ]]; then
    echo "ERROR: Student CSV not found."
    exit 1
fi

# Check CSV permissions
if [[ "$(stat -c '%a' "$LOCAL_CSV")" != "600" ]]; then
    echo "ERROR: students.csv must have permissions 600."
    exit 1
fi

echo "Starting student account distribution..."

FAILED=()

for NODE in "${COMPUTE_NODES[@]}"; do
    echo
    echo "======================================"
    echo "Processing $NODE"
    echo "======================================"

    if ! ssh "$REMOTE_USER@$NODE" \
        "sudo -n install -d -o root -g root -m 700 '$REMOTE_DIR'"; then
        echo "ERROR: Cannot prepare remote directory on $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Transfer the account creation script
    if ! cat "$LOCAL_SCRIPT" | ssh "$REMOTE_USER@$NODE" \
        "sudo -n tee '$REMOTE_SCRIPT' > /dev/null &&
         sudo -n chown root:root '$REMOTE_SCRIPT' &&
         sudo -n chmod 700 '$REMOTE_SCRIPT'"; then
        echo "ERROR: Failed to transfer script to $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Transfer the private student CSV through SSH
    if ! sudo cat "$LOCAL_CSV" | ssh "$REMOTE_USER@$NODE" \
        "sudo -n tee '$REMOTE_CSV' > /dev/null &&
         sudo -n chown root:root '$REMOTE_CSV' &&
         sudo -n chmod 600 '$REMOTE_CSV'"; then
        echo "ERROR: Failed to transfer CSV to $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Create accounts
    if ! ssh "$REMOTE_USER@$NODE" \
        "sudo -n python3 '$REMOTE_SCRIPT'"; then
        echo "ERROR: Account creation failed on $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Remove the transferred CSV
    if ! ssh "$REMOTE_USER@$NODE" \
        "sudo -n rm -f '$REMOTE_CSV'"; then
        echo "WARNING: Could not remove CSV from $NODE"
    fi

    echo "SUCCESS: Accounts processed on $NODE"
done

echo
echo "======================================"
echo "Distribution summary"
echo "======================================"

if (( ${#FAILED[@]} > 0 )); then
    echo "The following nodes reported errors:"
    printf ' - %s\n' "${FAILED[@]}"
    exit 1
else
    echo "All compute nodes processed successfully."
fi
