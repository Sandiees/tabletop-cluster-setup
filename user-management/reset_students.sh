#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
# Student account reset
#
# Master mode:
#   sudo ./reset_students.sh
#   sudo ./reset_students.sh --dry-run
#   sudo ./reset_students.sh --yes
#
# Compute mode (internal):
#   reset_students.sh --compute
#   Reads username<TAB>uid records from stdin.
# ============================================================

REMOTE_USER="admin"
REMOTE_SCRIPT="/usr/local/sbin/reset_students.sh"

COMPUTE_NODES=(
    "compute-node-01"
    # "compute-node-02"
    # "compute-node-03"
    # "compute-node-04"
)

CSV_FILE="/root/cluster-admin/user-management/students.csv"

K3S_SERVICE="k3s"
KUBECONFIG_ADMIN="/etc/rancher/k3s/k3s.yaml"
K3S_STARTED_BY_SCRIPT=false

DRY_RUN=false
AUTO_CONFIRM=false
MODE="master"

# ------------------------------------------------------------
# Argument handling
# ------------------------------------------------------------

while [[ $# -gt 0 ]]; do
    case "$1" in
        --compute)
            MODE="compute"
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --yes)
            AUTO_CONFIRM=true
            shift
            ;;
        *)
            echo "Unknown argument: $1"
            exit 1
            ;;
    esac
done

# ------------------------------------------------------------
# Common functions
# ------------------------------------------------------------

require_root() {
    if [[ "$EUID" -ne 0 ]]; then
        echo "ERROR: Run this script as root."
        exit 1
    fi
}

log() {
    echo "[$(date '+%H:%M:%S')] $*"
}

check_account_identity() {
    local username="$1"
    local uid="$2"
    local entry
    local uid_entry

    if [[ "$username" == "admin" || "$uid" -lt 1000 ]]; then
        echo "ERROR: Refusing to remove protected account: $username ($uid)"
        return 1
    fi

    entry="$(getent passwd "$username" || true)"
    uid_entry="$(getent passwd "$uid" || true)"

    if [[ -n "$entry" ]]; then
        local actual_uid
        actual_uid="$(cut -d: -f3 <<< "$entry")"

        if [[ "$actual_uid" != "$uid" ]]; then
            echo "ERROR: UID mismatch for $username."
            return 1
        fi
    fi

    if [[ -n "$uid_entry" ]]; then
        local actual_name
        actual_name="$(cut -d: -f1 <<< "$uid_entry")"

        if [[ "$actual_name" != "$username" ]]; then
            echo "ERROR: UID $uid belongs to $actual_name, not $username."
            return 1
        fi
    fi
}

# ------------------------------------------------------------
# Remove local files belonging to a UID
# ------------------------------------------------------------

remove_owned_files() {
    local uid="$1"

    log "Removing locally stored files owned by UID $uid"

    # Stay on the local root filesystem.
    # Do not traverse system pseudo-filesystems or shared storage.
    find / -xdev \
        \( -path /proc -o \
           -path /sys -o \
           -path /dev -o \
           -path /run -o \
           -path /shared \) -prune -o \
        -depth -uid "$uid" -print0 |
    while IFS= read -r -d '' file; do
        if [[ "$DRY_RUN" == true ]]; then
            echo "  Would delete: $file"
        else
            rm -rf --one-file-system -- "$file"
        fi
    done
}

# ------------------------------------------------------------
# Remove a local account
# ------------------------------------------------------------

remove_local_account() {
    local username="$1"
    local uid="$2"
    local remove_home="$3"

    check_account_identity "$username" "$uid"

    log "Processing $username (UID $uid)"

    if [[ "$DRY_RUN" == true ]]; then
        echo "  Would terminate processes owned by UID $uid"
        echo "  Would remove local files owned by UID $uid"

        if [[ "$remove_home" == true ]]; then
            echo "  Would remove /home/$username"
        fi

        echo "  Would delete account $username"
        return 0
    fi

    # Terminate any remaining processes.
    pkill -KILL -u "$uid" 2>/dev/null || true

    # Remove files on the local filesystem.
    remove_owned_files "$uid"

    # Only the master may remove the NFS home directories.
    if [[ "$remove_home" == true ]]; then
        local home="/home/$username"

        if [[ -L "$home" ]]; then
            echo "ERROR: Refusing to remove symlink $home"
            return 1
        fi

        if [[ -e "$home" ]]; then
            log "Removing home directory $home"
            rm -rf --one-file-system -- "$home"
        fi
    fi

    # Delete the account, but never use userdel -r on compute nodes.
    if getent passwd "$username" >/dev/null; then
        userdel "$username"
    fi

    # Remove local mail spool files if present.
    rm -f -- "/var/mail/$username" "/var/spool/mail/$username"

    log "Removed $username"
}

# ------------------------------------------------------------
# Compute-node mode
# ------------------------------------------------------------

compute_mode() {
    require_root

    local filesystem
    filesystem="$(findmnt -n -o FSTYPE --target /home)"

    if [[ "$filesystem" != nfs* ]]; then
        echo "ERROR: /home is not mounted using NFS."
        echo "Detected filesystem: $filesystem"
        echo "Aborting to protect shared home directories."
        exit 1
    fi

    log "Verified NFS mount at /home ($filesystem)"

    while IFS=$'\t' read -r username uid; do
        [[ -z "$username" ]] && continue

        if [[ ! "$uid" =~ ^[0-9]+$ ]]; then
            echo "ERROR: Invalid UID for $username"
            exit 1
        fi

        remove_local_account "$username" "$uid" false

    done

    log "Compute-node reset complete."
}


# ------------------------------------------------------------
# Kubernetes namespace cleanup (master only)
# ------------------------------------------------------------

remove_kubernetes_namespaces() {
    local manifest="$1"
    local username
    local uid
    local api_ready=false

    echo
    echo "=== Kubernetes namespace cleanup ==="

    # Dry-run: report intended deletions without starting K3s.
    if [[ "$DRY_RUN" == true ]]; then
        while IFS=$'\t' read -r username uid; do
            [[ -z "$username" ]] && continue
            echo "  Would delete Kubernetes namespace: $username"
        done < "$manifest"

        return 0
    fi

    if ! command -v kubectl >/dev/null 2>&1; then
        echo "ERROR: kubectl is not installed."
        return 1
    fi

    if [[ ! -f "$KUBECONFIG_ADMIN" ]]; then
        echo "ERROR: Administrator kubeconfig not found: $KUBECONFIG_ADMIN"
        return 1
    fi

    export KUBECONFIG="$KUBECONFIG_ADMIN"

    # Start K3s only if it was not already running.
    if ! systemctl is-active --quiet "$K3S_SERVICE"; then
        log "Starting K3s temporarily for namespace cleanup..."

        K3S_STARTED_BY_SCRIPT=true

        if ! systemctl start "$K3S_SERVICE"; then
            echo "ERROR: Could not start K3s."
            return 1
        fi
    else
        log "K3s is already running; leaving it running."
    fi

    # Wait up to two minutes for the API server.
    log "Waiting for Kubernetes API..."

    for _ in $(seq 1 60); do
        if kubectl get --raw=/readyz >/dev/null 2>&1; then
            api_ready=true
            break
        fi
        sleep 2
    done

    if [[ "$api_ready" != true ]]; then
        echo "ERROR: Kubernetes API did not become ready."
        return 1
    fi

    # Delete each student's namespace.
    while IFS=$'\t' read -r username uid; do
        [[ -z "$username" ]] && continue

        log "Deleting Kubernetes namespace: $username"

        if ! kubectl delete namespace "$username" \
            --ignore-not-found \
            --wait=true \
            --timeout=120s; then
            echo "ERROR: Failed to delete Kubernetes namespace: $username"
            return 1
        fi
    done < "$manifest"

    log "Kubernetes namespace cleanup completed."
}


# ------------------------------------------------------------
# Master mode: generate account manifest from CSV
# ------------------------------------------------------------

master_mode() {
    require_root

    if [[ ! -f "$CSV_FILE" ]]; then
        echo "ERROR: Student CSV not found: $CSV_FILE"
        exit 1
    fi

    if [[ "$(stat -c '%a' "$CSV_FILE")" != "600" ]] ||
       [[ "$(stat -c '%u' "$CSV_FILE")" != "0" ]]; then
        echo "ERROR: Student CSV must be root-owned with permissions 600."
        exit 1
    fi

    local manifest
    manifest="$(mktemp /run/student-reset.XXXXXX)"

    chmod 600 "$manifest"

    cleanup() {
        if [[ "$K3S_STARTED_BY_SCRIPT" == true ]]; then
            log "Stopping temporarily started K3s server..."

            if ! systemctl stop "$K3S_SERVICE"; then
                echo "WARNING: Could not stop temporary K3s service."
            fi

            K3S_STARTED_BY_SCRIPT=false
        fi

        rm -f "$manifest"
    }

    trap cleanup EXIT

    # Parse CSV properly and produce a password-free manifest.
    python3 - "$CSV_FILE" "$manifest" <<'PY'
import csv
import re
import sys

source, destination = sys.argv[1:3]

pattern = re.compile(r"^[a-z_][a-z0-9_-]*[$]?$")

with open(source, newline="", encoding="utf-8") as f:
    reader = csv.DictReader(f)

    required = {"username", "uid"}

    if not required.issubset(reader.fieldnames or []):
        raise SystemExit("ERROR: Invalid student CSV.")

    rows = list(reader)

seen_users = set()
seen_uids = set()

with open(destination, "w", encoding="utf-8") as f:
    for row in rows:
        username = (row["username"] or "").strip()
        uid = (row["uid"] or "").strip()

        if not pattern.fullmatch(username):
            raise SystemExit(f"ERROR: Invalid username: {username}")

        if username == "admin":
            raise SystemExit("ERROR: admin cannot be removed.")

        if not uid.isdigit() or int(uid) < 1000:
            raise SystemExit(f"ERROR: Invalid UID for {username}.")

        if username in seen_users or uid in seen_uids:
            raise SystemExit("ERROR: Duplicate username or UID.")

        seen_users.add(username)
        seen_uids.add(uid)

        f.write(f"{username}\t{uid}\n")

if not seen_users:
    raise SystemExit("ERROR: No student accounts found.")
PY

    local account_count
    account_count="$(wc -l < "$manifest")"

    log "Found $account_count student account(s)."

    echo
    echo "Accounts to be removed:"

    cat "$manifest" | while IFS=$'\t' read -r username uid; do
        echo "  $username (UID $uid)"
    done

    echo
    echo "The following will be removed:"
    echo "  - Student accounts on the master"
    echo "  - Student accounts on all compute nodes"
    echo "  - Student home directories on the master"
    echo "  - Student-owned files on local filesystems"
    echo "  - Student Slurm jobs"
    echo "  - Student Kubernetes namespaces and their resources"

    echo
    echo "The following will be preserved:"
    echo "  - admin and system accounts"
    echo "  - /shared"
    echo "  - Shared groups"

    if [[ "$DRY_RUN" == true ]]; then
        log "DRY RUN: No changes will be made."
    elif [[ "$AUTO_CONFIRM" != true ]]; then
        echo
        read -r -p "Type RESET to continue: " confirmation

        if [[ "$confirmation" != "RESET" ]]; then
            echo "Reset cancelled."
            exit 0
        fi
    fi

    # --------------------------------------------------------
    # Cancel Slurm jobs (only when Slurm is active)
    # --------------------------------------------------------

    if systemctl is-active --quiet slurmctld; then
        log "Slurm controller is active."

        if ! command -v scancel >/dev/null 2>&1 ||
           ! command -v squeue >/dev/null 2>&1; then
            echo "ERROR: Slurm is active, but scancel or squeue is missing."
            exit 1
        fi

        while IFS=$'\t' read -r username uid; do
            log "Cancelling Slurm jobs for $username"

            if [[ "$DRY_RUN" == true ]]; then
                echo "  Would run: scancel -u $username"
            else
                if ! timeout 15s scancel -u "$username"; then
                    echo "ERROR: Could not cancel Slurm jobs for $username."
                    echo "Slurm may be unresponsive. Aborting reset."
                    exit 1
                fi
            fi
        done < "$manifest"

        if [[ "$DRY_RUN" != true ]]; then
            log "Waiting for Slurm jobs to finish..."

            deadline=$((SECONDS + 60))

            while IFS=$'\t' read -r username uid; do
                while true; do
                    if ! jobs="$(timeout 10s squeue -h -u "$username")"; then
                        echo "ERROR: Could not query Slurm jobs for $username."
                        echo "Aborting reset."
                        exit 1
                    fi

                    [[ -z "$jobs" ]] && break

                    if (( SECONDS >= deadline )); then
                        echo "ERROR: Jobs for $username did not terminate."
                        exit 1
                    fi

                    sleep 2
                done
            done < "$manifest"
        fi

    else
        log "Slurm controller is inactive."
        log "Skipping Slurm job cancellation."
        echo "WARNING: Slurm jobs cannot be checked while slurmctld is stopped."
    fi

    # --------------------------------------------------------
    # Distribute reset script to compute nodes
    # --------------------------------------------------------

    local script_path
    script_path="$(readlink -f "$0")"

    local failed=()

    for node in "${COMPUTE_NODES[@]}"; do
        log "Resetting accounts on $node"

        if [[ "$DRY_RUN" == true ]]; then
            echo "  Would install reset script and execute compute mode."
            continue
        fi

        if ! sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$node" \
            "sudo -n install -o root -g root -m 700 /dev/stdin '$REMOTE_SCRIPT' \
            < /dev/null" < "$script_path"; then
            echo "ERROR: Could not install reset script on $node."
            failed+=("$node")
            continue
        fi

        if ! sudo -u "$REMOTE_USER" ssh "$REMOTE_USER@$node" \
            "sudo -n '$REMOTE_SCRIPT' --compute" < "$manifest"; then
            echo "ERROR: Reset failed on $node."
            failed+=("$node")
            continue
        fi

        log "Successfully reset $node"
    done

    if (( ${#failed[@]} > 0 )); then
        echo
        echo "ERROR: Some compute nodes failed:"
        printf ' - %s\n' "${failed[@]}"
        echo "Master accounts have NOT been removed."
        exit 1
    fi

    # --------------------------------------------------------
    # Remove Kubernetes namespaces
    # --------------------------------------------------------

    remove_kubernetes_namespaces "$manifest"

    # --------------------------------------------------------
    # Reset master accounts last
    # --------------------------------------------------------

    while IFS=$'\t' read -r username uid; do
        remove_local_account "$username" "$uid" true
    done < "$manifest"

    log "Master reset complete."
    log "Student account reset finished successfully."

    # Run cleanup while the local manifest variable is still in scope.
    trap - EXIT
    cleanup
}

# ------------------------------------------------------------
# Entry point
# ------------------------------------------------------------

if [[ "$MODE" == "compute" ]]; then
    compute_mode
else
    master_mode
fi
