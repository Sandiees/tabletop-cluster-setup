# Cluster Mode Switcher

The Raspberry Pi cluster supports two workload management systems:

- **Slurm:** A workload manager designed for submitting and scheduling batch jobs.
- **Kubernetes:** A container orchestration platform used to deploy and manage containerized applications.

Both systems are installed on the cluster, but **only one scheduler should be active at a time**.

The `cluster-mode` utility manages the transition between these two modes. It is installed automatically on the master node during setup.

## 1. Overview

The mode switcher is responsible for:

- Checking the status of Slurm and Kubernetes services.
- Checking whether the cluster is ready for a mode change.
- Stopping the currently active scheduler.
- Starting the selected scheduler.
- Enabling the selected scheduler to start automatically.
- Disabling automatic startup of the inactive scheduler.
- Recording the selected mode.

The utility runs on the master node and communicates with compute nodes over SSH.

### Service configuration

The following services are managed:

| Node | Slurm | Kubernetes |
|---|---|---|
| Master | `slurmctld` | `k3s` |
| Compute nodes | `slurmd` | `k3s-agent` |

Other cluster services, such as SSH, NFS, Prometheus, Grafana, and Node Exporter, are not affected by mode switching.

## 2. Installation

The mode switcher is installed automatically as part of the master setup.

Its installed location is:

```text
/usr/local/sbin/cluster-mode
```

The setup process installs it with executable permissions, so no additional installation or configuration is required.

All commands should be run from the master node using `sudo`.

## 3. Available commands

### Check the current status

```bash
sudo cluster-mode status
```

Displays the status of Slurm and Kubernetes services on the master and configured compute nodes.

It also displays the currently selected mode, if one has been recorded.

This command is useful for checking whether the cluster is running in Slurm or Kubernetes mode.

### Check whether switching is safe

```bash
sudo cluster-mode check
```

Performs checks before a mode change.

The checks include:

- SSH connectivity to the configured compute nodes.
- Passwordless remote sudo access.
- Active Slurm jobs.
- Active Kubernetes user workloads.

If a check fails, the utility reports the problem and prevents the mode change.

This command does not change any services.

### Switch to Slurm

```bash
sudo cluster-mode slurm
```

Activates Slurm mode.

The utility:

1. Checks whether switching is safe.
2. Stops Kubernetes services.
3. Enables Slurm services.
4. Starts Slurm services.
5. Records Slurm as the selected mode.

After the switch, Slurm is configured to start automatically, while Kubernetes is disabled from automatic startup.

### Switch to Kubernetes

```bash
sudo cluster-mode kubernetes
```

Activates Kubernetes mode.

The utility:

1. Checks whether switching is safe.
2. Stops Slurm services.
3. Enables Kubernetes services.
4. Starts Kubernetes services.
5. Records Kubernetes as the selected mode.

After the switch, Kubernetes is configured to start automatically, while Slurm is disabled from automatic startup.

## 4. Switching modes safely

Before switching modes, make sure that students have finished their work.

The mode switcher checks for active workloads to avoid interrupting jobs or applications.

### Slurm workloads

Check the current Slurm jobs:

```bash
squeue
```

If jobs are still running or pending, wait for them to finish or handle them appropriately before switching modes.

### Kubernetes workloads

Check Pods across all namespaces:

```bash
sudo kubectl get pods --all-namespaces
```

Check Jobs:

```bash
sudo kubectl get jobs --all-namespaces
```

Check Deployments:

```bash
sudo kubectl get deployments --all-namespaces
```

Before switching away from Kubernetes, remove the user workloads that are no longer needed.

For example, the teaching examples can be removed with:

```bash
sudo kubectl delete namespace kubernetes-examples
```

The mode switcher does not automatically delete workloads or terminate jobs.

**Important:** Do not force a mode change while students are still using the cluster.

## 5. Typical workflow

A typical teaching session might use the following workflow.

### Start a Slurm session

First, check the cluster:

```bash
sudo cluster-mode status
```

Then activate Slurm:

```bash
sudo cluster-mode slurm
```

Students can now submit Slurm jobs.

### Switch to a Kubernetes session

After students have finished their Slurm jobs, check that no jobs remain:

```bash
squeue
```

Switch to Kubernetes:

```bash
sudo cluster-mode kubernetes
```

Check that the nodes are ready:

```bash
sudo kubectl get nodes
```

Students can now deploy Kubernetes workloads.

### Return to Slurm

After students have finished their Kubernetes work, remove their workloads and check that switching is safe:

```bash
sudo cluster-mode check
```

Then switch back:

```bash
sudo cluster-mode slurm
```

## 6. Troubleshooting

### A compute node is unreachable

The mode switcher requires SSH access to the configured compute nodes.

Check connectivity from the master:

```bash
ssh admin@compute-node-01
```

Also check that passwordless sudo works:

```bash
ssh admin@compute-node-01 'sudo -n true'
```

If either command fails, investigate the node's network connection, SSH configuration, and sudo permissions.

### The safety check reports active Slurm jobs

Check the queue:

```bash
squeue
```

Wait for the jobs to finish or handle them appropriately before trying again.

### The safety check reports Kubernetes workloads

Inspect the workloads:

```bash
sudo kubectl get pods --all-namespaces
sudo kubectl get jobs --all-namespaces
sudo kubectl get deployments --all-namespaces
```

Remove the workloads that are no longer needed and run the check again.

### A scheduler fails to start

Inspect the relevant systemd service.

For Slurm on the master:

```bash
sudo systemctl status slurmctld
```

For Kubernetes on the master:

```bash
sudo systemctl status k3s
```

On a compute node, check:

```bash
sudo systemctl status slurmd
sudo systemctl status k3s-agent
```

System logs can provide additional information:

```bash
sudo journalctl -u k3s -n 50 --no-pager
```

Replace `k3s` with the relevant service name when investigating another service.

If a mode switch fails, inspect the service status on all configured nodes before attempting another switch. The utility does not provide automatic rollback, so a failed transition may require manual recovery.

## 7. Important considerations

- Run the mode switcher only from the master node.
- Use `sudo` for all mode-switcher commands.
- Only one scheduler should be active at a time.
- Do not switch modes while user workloads are active.
- The utility does not delete workloads or terminate jobs automatically.
- Monitoring, networking, SSH, and shared storage services remain active regardless of the selected mode.
- The selected mode controls which scheduler services are enabled for automatic startup.
- Newly configured compute nodes must be included in the mode switcher's node configuration.

## 8. Quick reference

| Command | Purpose |
|---|---|
| `sudo cluster-mode status` | Show scheduler service status |
| `sudo cluster-mode check` | Check whether switching is safe |
| `sudo cluster-mode slurm` | Activate Slurm mode |
| `sudo cluster-mode kubernetes` | Activate Kubernetes mode |

The mode switcher provides a consistent way to manage the two scheduling systems without requiring the administrator to manually start and stop services on every node.