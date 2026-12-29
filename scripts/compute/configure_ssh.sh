
#!/bin/bash
set -euo pipefail

ADMIN_USER="admin"
MASTER_PUBLIC_KEY="/home/${ADMIN_USER}/.ssh/id_ed25519.pub"

KEY_DIR="/etc/ssh/authorized_keys"
LOCAL_KEY="${KEY_DIR}/${ADMIN_USER}"

SSHD_CONFIG_DIR="/etc/ssh/sshd_config.d"
SSHD_DROPIN="${SSHD_CONFIG_DIR}/00-cluster-authorized-keys.conf"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Please run this script as root (using sudo)."
    exit 1
fi

echo "Configuring local SSH authorized keys..."

# The public key is stored on the master's shared home directory.
if [[ ! -r "$MASTER_PUBLIC_KEY" ]]; then
    echo "ERROR: Cannot read master's public key: $MASTER_PUBLIC_KEY"
    echo "Make sure /home is mounted and the master SSH key exists."
    exit 1
fi

if ! ssh-keygen -lf "$MASTER_PUBLIC_KEY" >/dev/null 2>&1; then
    echo "ERROR: The master's public key is invalid."
    exit 1
fi

if ! command -v sshd >/dev/null 2>&1; then
    echo "ERROR: OpenSSH server is not installed."
    exit 1
fi

# Install the public key on the local filesystem, not on NFS.
install -d -o root -g root -m 0755 "$KEY_DIR"

TEMP_KEY="$(mktemp "${KEY_DIR}/.admin.XXXXXX")"
trap 'rm -f "$TEMP_KEY"' EXIT

install -o root -g root -m 0600 "$MASTER_PUBLIC_KEY" "$TEMP_KEY"
mv -f "$TEMP_KEY" "$LOCAL_KEY"
trap - EXIT

# Tell sshd to use the local key file for authentication.
install -d -o root -g root -m 0755 "$SSHD_CONFIG_DIR"

TEMP_CONFIG="$(mktemp "${SSHD_CONFIG_DIR}/.cluster-ssh.XXXXXX")"
trap 'rm -f "$TEMP_CONFIG"' EXIT

cat > "$TEMP_CONFIG" <<EOF
# Use locally stored keys so SSH authentication does not depend on NFS.
AuthorizedKeysFile ${KEY_DIR}/%u
EOF

chmod 0644 "$TEMP_CONFIG"
chown root:root "$TEMP_CONFIG"
mv -f "$TEMP_CONFIG" "$SSHD_DROPIN"
trap - EXIT

# Validate the resulting SSH configuration before reloading sshd.
if ! sshd -t; then
    echo "ERROR: sshd configuration validation failed."
    exit 1
fi

EFFECTIVE_KEYS="$(sshd -T | awk '$1 == "authorizedkeysfile" {
    print $2
}')"

if [[ "$EFFECTIVE_KEYS" != "${KEY_DIR}/%u" ]]; then
    echo "ERROR: sshd is not using the expected local authorized_keys path."
    echo "Effective setting: $EFFECTIVE_KEYS"
    exit 1
fi

systemctl reload ssh.service

echo
echo "Local SSH authorized keys configured successfully."
echo "Authorized key: $LOCAL_KEY"
echo "sshd AuthorizedKeysFile: $EFFECTIVE_KEYS"
