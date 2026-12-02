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
    # "compute-node-02"
    # "compute-node-03"
    # "compute-node-04"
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

# Check CSV permissions and ownership
if [[ "$(sudo stat -c '%a' "$LOCAL_CSV")" != "600" ]]; then
    echo "ERROR: students.csv must have permissions 600."
    exit 1
fi

if [[ "$(sudo stat -c '%U' "$LOCAL_CSV")" != "root" ]]; then
    echo "ERROR: students.csv must be owned by root."
    exit 1
fi

# Create a temporary CSV without passwords.
COMPUTE_CSV="$(sudo mktemp /run/cluster-students.XXXXXX.csv)"

cleanup() {
    sudo rm -f "$COMPUTE_CSV"
}

trap cleanup EXIT

sudo python3 - "$LOCAL_CSV" "$COMPUTE_CSV" <<'PY'
import csv
import sys

source, destination = sys.argv[1:3]

columns = ["username", "fullname", "uid", "group", "gid"]

with open(source, newline="", encoding="utf-8") as src:
    reader = csv.DictReader(src)

    if not set(columns + ["password"]).issubset(reader.fieldnames or []):
        raise SystemExit("ERROR: Invalid master CSV format.")

    with open(destination, "w", newline="", encoding="utf-8") as dst:
        writer = csv.DictWriter(dst, fieldnames=columns)
        writer.writeheader()

        for row in reader:
            writer.writerow({key: row[key] for key in columns})
PY

sudo chmod 600 "$COMPUTE_CSV"

echo "Starting student account distribution..."

FAILED=()

for NODE in "${COMPUTE_NODES[@]}"; do
    echo
    echo "======================================"
    echo "Processing $NODE"
    echo "======================================"

    # Prepare the remote directory.
    if ! sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
        "sudo -n install -d -o root -g root -m 700 '$REMOTE_DIR'"; then
        echo "ERROR: Cannot prepare remote directory on $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Transfer the account creation script.
    if ! cat "$LOCAL_SCRIPT" | sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
        "sudo -n tee '$REMOTE_SCRIPT' > /dev/null &&
         sudo -n chown root:root '$REMOTE_SCRIPT' &&
         sudo -n chmod 700 '$REMOTE_SCRIPT'"; then
        echo "ERROR: Failed to transfer script to $NODE"
        FAILED+=("$NODE")
        continue
    fi

    # Transfer the password-free CSV.
    # The local root shell opens the file and passes it through SSH.
    if ! sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
        "sudo -n tee '$REMOTE_CSV' > /dev/null &&
         sudo -n chown root:root '$REMOTE_CSV' &&
         sudo -n chmod 600 '$REMOTE_CSV'" < "$COMPUTE_CSV"; then
        echo "ERROR: Failed to transfer CSV to $NODE"

        sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
            "sudo -n rm -f '$REMOTE_CSV'" || true

        FAILED+=("$NODE")
        continue
    fi

    # Create accounts without creating home directories.
    if sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
        "sudo -n python3 '$REMOTE_SCRIPT' \
         --mode compute '$REMOTE_CSV'"; then
        echo "SUCCESS: Accounts processed on $NODE"
        STATUS=0
    else
        echo "ERROR: Account creation failed on $NODE"
        STATUS=1
    fi

    # Always remove the transferred CSV.
    if ! sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$NODE" \
        "sudo -n rm -f '$REMOTE_CSV'"; then
        echo "WARNING: Could not remove CSV from $NODE"
    fi

    if (( STATUS != 0 )); then
        FAILED+=("$NODE")
    fi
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
