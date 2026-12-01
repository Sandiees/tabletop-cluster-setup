#!/usr/bin/env bash
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
    echo "Please run this script with sudo."
    exit 1
fi

# Raspberry Pi OS Bookworm and later
if [[ -f /boot/firmware/cmdline.txt ]]; then
    CMDLINE_FILE="/boot/firmware/cmdline.txt"
elif [[ -f /boot/cmdline.txt ]]; then
    CMDLINE_FILE="/boot/cmdline.txt"
else
    echo "Could not find the kernel command-line file."
    exit 1
fi

# Avoid adding the parameter more than once.
if grep -Eq '(^|[[:space:]])cgroup_enable=memory([[:space:]]|$)' "$CMDLINE_FILE"; then
    echo "Memory cgroups are already enabled."
    exit 0
fi

# cmdline.txt must contain exactly one line.
if [[ "$(awk 'END { print NR }' "$CMDLINE_FILE")" -ne 1 ]]; then
    echo "Unexpected format in $CMDLINE_FILE. Refusing to modify it."
    exit 1
fi

BACKUP_FILE="${CMDLINE_FILE}.bak"

if [[ ! -e "$BACKUP_FILE" ]]; then
    cp -a "$CMDLINE_FILE" "$BACKUP_FILE"
    echo "Created backup: $BACKUP_FILE"
fi

TMP_FILE="$(mktemp "${CMDLINE_FILE}.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

printf '%s cgroup_enable=memory\n' "$(cat "$CMDLINE_FILE")" > "$TMP_FILE"

chmod --reference="$CMDLINE_FILE" "$TMP_FILE"
chown --reference="$CMDLINE_FILE" "$TMP_FILE"

mv "$TMP_FILE" "$CMDLINE_FILE"
trap - EXIT

echo "Enabled memory cgroups."
echo "A reboot is required."
