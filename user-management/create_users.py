#!/usr/bin/env python3

import argparse
import csv
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

DEFAULT_CSV = Path(
    "/root/cluster-admin/user-management/students.csv"
)

KUBERNETES_SETUP = Path(
    "/root/cluster-admin/user-management/configure_kubernetes_users.sh"
)

USERNAME_PATTERN = re.compile(r"^[a-z_][a-z0-9_-]*[$]?$")
GROUP_PATTERN = re.compile(r"^[a-z_][a-z0-9_-]*$")

MASTER_COLUMNS = {
    "username", "fullname", "uid", "group", "gid", "password"
}

COMPUTE_COLUMNS = {
    "username", "fullname", "uid", "group", "gid"
}


def run(command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def get_entry(database, name):
    result = subprocess.run(
        ["getent", database, name],
        text=True,
        capture_output=True
    )

    return result.stdout.strip() if result.returncode == 0 else None


def verify_nfs_home():
    result = subprocess.run(
        ["findmnt", "-n", "-o", "FSTYPE", "--target", "/home"],
        text=True,
        capture_output=True
    )

    if result.returncode != 0:
        raise RuntimeError("Cannot determine the filesystem mounted at /home.")

    filesystem = result.stdout.strip()

    if not filesystem.startswith("nfs"):
        raise RuntimeError(
            f"/home is not mounted using NFS (detected: {filesystem}). "
            "Aborting to protect the home directories."
        )

    print(f"Verified NFS mount at /home ({filesystem}).")


def ensure_group(group_name, gid):
    existing = get_entry("group", group_name)

    if existing:
        fields = existing.split(":")

        if int(fields[2]) != gid:
            raise RuntimeError(
                f"Group {group_name} exists with GID {fields[2]}, "
                f"but the CSV specifies {gid}."
            )

        return

    gid_owner = get_entry("group", str(gid))

    if gid_owner:
        raise RuntimeError(
            f"GID {gid} is already used by {gid_owner.split(':')[0]}."
        )

    print(f"Creating group {group_name} (GID {gid})")

    run(["groupadd", "--gid", str(gid), group_name])


def ensure_master_home(username, uid, gid):
    home = Path("/home") / username

    if home.is_symlink():
        raise RuntimeError(f"Home directory is a symbolic link: {home}")

    if not home.exists():
        home.mkdir(mode=0o700)

    if not home.is_dir():
        raise RuntimeError(f"Home path exists but is not a directory: {home}")

    os.chown(home, uid, gid)
    os.chmod(home, 0o700)


def create_user(row, mode):
    username = row["username"]
    fullname = row["fullname"]
    uid = int(row["uid"])
    group_name = row["group"]
    gid = int(row["gid"])

    if not USERNAME_PATTERN.fullmatch(username):
        raise ValueError(f"Invalid username: {username}")

    if not GROUP_PATTERN.fullmatch(group_name):
        raise ValueError(f"Invalid group name: {group_name}")

    if uid < 1000 or gid < 1000:
        raise ValueError(f"UID and GID must be at least 1000: {username}")

    if not fullname:
        raise ValueError(f"Missing fullname for {username}")

    password = row.get("password", "")

    if mode == "master":
        if not password:
            raise ValueError(f"Missing password for {username}")

        if any(char in password for char in ("\n", "\r", ":")):
            raise ValueError(
                f"Password for {username} contains an unsupported character."
            )

    ensure_group(group_name, gid)

    existing = get_entry("passwd", username)

    if existing:
        fields = existing.split(":")
        existing_uid = int(fields[2])
        existing_gid = int(fields[3])

        if existing_uid != uid or existing_gid != gid:
            raise RuntimeError(
                f"Existing account {username} has UID/GID "
                f"{existing_uid}/{existing_gid}, "
                f"expected {uid}/{gid}."
            )

        print(f"User {username} already exists.")

        if mode == "master":
            ensure_master_home(username, uid, gid)

        else:
            # Ensure compute-node accounts cannot authenticate
            # using a local password.
            run(["passwd", "--lock", username])

        print(f"Verified {username}")
        return

    uid_owner = get_entry("passwd", str(uid))

    if uid_owner:
        raise RuntimeError(
            f"UID {uid} is already used by {uid_owner.split(':')[0]}."
        )

    home = Path("/home") / username

    if mode == "master" and home.exists():
        raise RuntimeError(
            f"Home directory already exists without a matching account: {home}. "
            "Inspect it before proceeding."
        )

    print(f"Creating user {username} (UID {uid})")

    command = [
        "useradd",
        "--uid", str(uid),
        "--gid", group_name,
        "--home-dir", str(home),
        "--shell", "/bin/bash",
        "--comment", fullname,
    ]

    if mode == "master":
        command.append("--create-home")
    else:
        command.append("--no-create-home")

    command.append(username)

    run(command)

    if mode == "master":
        ensure_master_home(username, uid, gid)

        # Set the initial password.
        run(
            ["chpasswd"],
            input=f"{username}:{password}\n",
            text=True
        )

        # Require a password change at first login.
        run(["chage", "--lastday", "0", username])

    else:
        # No password is distributed to compute nodes.
        run(["passwd", "--lock", username])

    print(f"Created {username}")


def load_csv(csv_file, mode):
    required_columns = (
        MASTER_COLUMNS if mode == "master" else COMPUTE_COLUMNS
    )

    if not csv_file.is_file():
        raise RuntimeError(f"CSV file not found: {csv_file}")

    file_stat = csv_file.stat()

    if stat.S_IMODE(file_stat.st_mode) & 0o077:
        raise RuntimeError(
            f"Unsafe permissions on {csv_file}. Set them to 600."
        )

    if file_stat.st_uid != 0:
        raise RuntimeError(f"{csv_file} must be owned by root.")

    with csv_file.open(newline="", encoding="utf-8") as csv_file_handle:
        reader = csv.DictReader(csv_file_handle)

        if not required_columns.issubset(reader.fieldnames or []):
            raise RuntimeError(
                "CSV must contain these columns: "
                + ", ".join(sorted(required_columns))
            )

        rows = []

        for row in reader:
            if None in row or any(value is None for value in row.values()):
                raise RuntimeError("CSV contains a row with missing fields.")

            rows.append({
                key: value.strip() if value is not None else ""
                for key, value in row.items()
            })

    if not rows:
        raise RuntimeError("The CSV contains no users.")

    usernames = [row["username"] for row in rows]

    if len(usernames) != len(set(usernames)):
        raise RuntimeError("The CSV contains duplicate usernames.")

    uids = [int(row["uid"]) for row in rows]

    if len(uids) != len(set(uids)):
        raise RuntimeError("The CSV contains duplicate UIDs.")

    groups = {}

    for row in rows:
        name = row["group"]
        gid = int(row["gid"])

        if name in groups and groups[name] != gid:
            raise RuntimeError(
                f"Group {name} has conflicting GIDs in the CSV."
            )

        if gid in groups.values() and groups.get(name) != gid:
            raise RuntimeError(
                f"GID {gid} is assigned to multiple groups in the CSV."
            )

        groups[name] = gid

    return rows


def main():
    parser = argparse.ArgumentParser(
        description="Create student accounts on Raspberry Pi cluster nodes."
    )

    parser.add_argument(
        "--mode",
        choices=["master", "compute"],
        required=True,
        help="master creates home directories and configures passwords; "
             "compute creates local accounts only."
    )

    parser.add_argument(
        "csv_file",
        nargs="?",
        type=Path,
        default=DEFAULT_CSV
    )

    args = parser.parse_args()

    if os.geteuid() != 0:
        sys.exit("Run this script as root.")

    try:
        if args.mode == "compute":
            verify_nfs_home()

        rows = load_csv(args.csv_file, args.mode)

        print(
            f"Preparing {len(rows)} account(s) "
            f"in {args.mode} mode."
        )

        for row in rows:
            create_user(row, args.mode)

        if args.mode == "master":
            if not KUBERNETES_SETUP.is_file():
                raise RuntimeError(
                    f"Kubernetes user setup script not found: {KUBERNETES_SETUP}"
                )

            usernames = [row["username"] for row in rows]

            print("Configuring Kubernetes access for students...")

            run([
                "bash",
                str(KUBERNETES_SETUP),
                *usernames,
            ])

        print("User account setup complete.")

    except (RuntimeError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"ERROR: {error}")


if __name__ == "__main__":
    main()
