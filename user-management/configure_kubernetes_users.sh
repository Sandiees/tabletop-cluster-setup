#!/usr/bin/env bash
set -Eeuo pipefail

# Configure namespace-scoped Kubernetes access for student accounts.
#
# Usage:
#   sudo ./configure_kubernetes_users.sh student-1 student-2
#
# This script runs on the master. Student home directories are shared
# through NFS, so kubeconfig files are available on all cluster nodes.

API_SERVER="https://10.42.0.1:6443"
K3S_SERVICE="k3s"
KUBECONFIG_ADMIN="/etc/rancher/k3s/k3s.yaml"
CA_CERT="/var/lib/rancher/k3s/server/tls/server-ca.crt"

USERNAME_PATTERN='^[a-z_][a-z0-9_-]*[$]?$'

STARTED_K3S=false

log() {
    echo "[$(date '+%H:%M:%S')] $*"
}

cleanup() {
    local status=$?

    if [[ "$STARTED_K3S" == true ]]; then
        log "Stopping temporary K3s server..."
        systemctl stop "$K3S_SERVICE" || \
            echo "WARNING: Could not stop K3s."
    fi

    exit "$status"
}

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Run this script as root."
    exit 1
fi

if (( $# == 0 )); then
    echo "Usage: $0 username [username ...]"
    exit 1
fi

if ! command -v k3s >/dev/null 2>&1; then
    echo "ERROR: K3s is not installed."
    exit 1
fi

if [[ ! -f "$KUBECONFIG_ADMIN" || ! -f "$CA_CERT" ]]; then
    echo "ERROR: K3s administrator kubeconfig or CA certificate not found."
    exit 1
fi

# Validate all usernames before making any changes.
declare -A SEEN=()

for username in "$@"; do
    if [[ ! "$username" =~ $USERNAME_PATTERN ]]; then
        echo "ERROR: Invalid username: $username"
        exit 1
    fi

    if [[ "$username" == "admin" ]]; then
        echo "ERROR: admin cannot be configured as a student."
        exit 1
    fi

    if [[ -n "${SEEN[$username]+x}" ]]; then
        echo "ERROR: Duplicate username: $username"
        exit 1
    fi

    SEEN["$username"]=1

    if ! getent passwd "$username" >/dev/null; then
        echo "ERROR: Linux account does not exist: $username"
        exit 1
    fi

    if [[ ! -d "/home/$username" || -L "/home/$username" ]]; then
        echo "ERROR: Invalid or missing home directory: /home/$username"
        exit 1
    fi
done

# Use the administrator kubeconfig only inside this root-owned script.
export KUBECONFIG="$KUBECONFIG_ADMIN"

if ! systemctl is-active --quiet "$K3S_SERVICE"; then
    log "Starting K3s temporarily..."
    STARTED_K3S=true
    trap cleanup EXIT
    systemctl start "$K3S_SERVICE"
fi

log "Waiting for Kubernetes API..."

READY=false

for _ in $(seq 1 60); do
    if kubectl get --raw=/readyz >/dev/null 2>&1; then
        READY=true
        break
    fi
    sleep 2
done

if [[ "$READY" != true ]]; then
    echo "ERROR: Kubernetes API did not become ready."
    exit 1
fi

# Read the cluster CA certificate and encode it for kubeconfig.
CA_DATA="$(base64 -w 0 "$CA_CERT")"

for username in "$@"; do
    log "Configuring Kubernetes access for $username..."

    namespace="$username"
    service_account="student"
    token_secret="student-access-token"
    role_binding="student-edit"

    # Create the student's namespace if it does not already exist.
    kubectl create namespace "$namespace" \
        --dry-run=client -o yaml | kubectl apply -f -

    # Create a dedicated ServiceAccount.
    kubectl create serviceaccount "$service_account" \
        --namespace "$namespace" \
        --dry-run=client -o yaml | kubectl apply -f -

    # Grant the built-in edit role only within this namespace.
    kubectl create rolebinding "$role_binding" \
        --namespace "$namespace" \
        --clusterrole=edit \
        --serviceaccount="$namespace:$service_account" \
        --dry-run=client -o yaml | kubectl apply -f -

    # Create a persistent ServiceAccount token Secret.
    # Kubernetes populates its token and CA data automatically.
    kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${token_secret}
  namespace: ${namespace}
  annotations:
    kubernetes.io/service-account.name: ${service_account}
type: kubernetes.io/service-account-token
EOF

    # Wait for the ServiceAccount token controller to populate the Secret.
    TOKEN=""

    for _ in $(seq 1 30); do
        TOKEN="$(kubectl get secret "$token_secret" \
            --namespace "$namespace" \
            -o jsonpath='{.data.token}' 2>/dev/null || true)"

        if [[ -n "$TOKEN" ]]; then
            break
        fi

        sleep 1
    done

    if [[ -z "$TOKEN" ]]; then
        echo "ERROR: Kubernetes did not generate a token for $username."
        exit 1
    fi

    TOKEN="$(printf '%s' "$TOKEN" | base64 -d)"

    # Install a private kubeconfig in the student's shared home directory.
    kube_dir="/home/$username/.kube"
    kubeconfig="$kube_dir/config"

    install -d -o "$username" -g "$(id -gn "$username")" -m 0700 \
        "$kube_dir"

    temporary_config="$(mktemp "$kube_dir/config.XXXXXX")"

    cat > "$temporary_config" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: tabletop-cluster
    cluster:
      server: ${API_SERVER}
      certificate-authority-data: ${CA_DATA}
contexts:
  - name: ${namespace}
    context:
      cluster: tabletop-cluster
      namespace: ${namespace}
      user: ${username}
current-context: ${namespace}
users:
  - name: ${username}
    user:
      token: ${TOKEN}
EOF

    chown "$username:$(id -gn "$username")" "$temporary_config"
    chmod 0600 "$temporary_config"
    mv -f "$temporary_config" "$kubeconfig"

    log "Kubernetes access configured for $username."
done

log "Kubernetes user configuration complete."
