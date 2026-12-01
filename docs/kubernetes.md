# Kubernetes on the Cluster

This document explains how Kubernetes is configured and used on the Raspberry Pi cluster.

The cluster uses [K3s](https://k3s.io/), a lightweight Kubernetes distribution designed for resource-constrained environments. It provides the same fundamental Kubernetes functionality as a full Kubernetes installation, with lower resource requirements.

Kubernetes and Slurm are configured to run on the same cluster, but **only one scheduler should be active at a time**. The `cluster-mode` utility on the master node handles switching between them.

## 1. Cluster architecture

The cluster consists of one master node and four compute nodes.

| Node | Hostname | IP address | Role |
|---|---|---|---|
| Master | `master-node` | `10.42.0.1` | Kubernetes control plane |
| Compute 1 | `compute-node-01` | `10.42.0.2` | Kubernetes worker |
| Compute 2 | `compute-node-02` | `10.42.0.3` | Kubernetes worker |
| Compute 3 | `compute-node-03` | `10.42.0.4` | Kubernetes worker |
| Compute 4 | `compute-node-04` | `10.42.0.5` | Kubernetes worker |

The master runs the K3s server, which provides the Kubernetes API and manages the cluster. The compute nodes run K3s agents and execute workloads scheduled by Kubernetes.

Kubernetes uses the following network ranges:

| Purpose | Network |
|---|---|
| Cluster LAN | `10.42.0.0/24` |
| Pod network | `10.43.0.0/16` |
| Service network | `10.44.0.0/16` |

The cluster LAN is used for communication between nodes. Pods and Kubernetes services use their respective internal network ranges.

## 2. Automatic installation and configuration

Kubernetes is installed automatically as part of the normal cluster setup.

### Master node

When the master setup is run, it:

1. Installs and configures the K3s server.
2. Configures the Kubernetes network settings.
3. Makes the K3s agent token available to compute-node setup.
4. Prepares the container images used by the Kubernetes examples.
5. Installs the `cluster-mode` utility.

### Compute nodes

When a compute node is configured, its setup:

1. Installs and configures the K3s agent.
2. Connects the agent to the master.
3. Prepares the container images used by the Kubernetes examples.

Each node maintains its own local container image cache. Preparing images on one node does not make them available on other nodes.

### Starting Kubernetes

Kubernetes services are not automatically started during installation. The `cluster-mode` utility manages which scheduler is active.

This prevents Slurm and Kubernetes from being started simultaneously.

To activate Kubernetes, run:
```bash
sudo cluster-mode kubernetes
```

For more information about switching between Slurm and Kubernetes,
see [Cluster Mode Switcher](cluster-mode.md).


## 4. Checking the Kubernetes cluster

The Kubernetes command-line tool is available through K3s.

Run commands from the master using `sudo kubectl`.

### List cluster nodes

```bash
sudo kubectl get nodes
```

A healthy cluster should show all configured nodes with a `Ready` status.

For more detailed information:

```bash
sudo kubectl get nodes -o wide
```

### Inspect cluster resources

List pods in all namespaces:

```bash
sudo kubectl get pods --all-namespaces
```

List services:

```bash
sudo kubectl get services --all-namespaces
```

List deployments:

```bash
sudo kubectl get deployments --all-namespaces
```

### Inspect a specific node

```bash
sudo kubectl describe node compute-node-01
```

This displays information about the node, including its available resources, labels, conditions, and scheduled workloads.

## 5. Running the Kubernetes examples

Example manifests are stored in the repository under:

```text
examples/kubernetes/
```

During master setup, the examples are copied to the shared filesystem:

```text
/shared/examples/kubernetes/
```

This makes them accessible from the master and compute nodes.

The examples demonstrate three common Kubernetes resource types:

- **Pods:** Run one or more containers.
- **Jobs:** Run tasks that should complete successfully.
- **Deployments:** Maintain a specified number of running application replicas.

### Prerequisites

Before running the examples:

1. Switch the cluster to Kubernetes mode.
2. Check that the nodes are ready:

   ```bash
   sudo kubectl get nodes
   ```

3. Make sure the required container images have been prepared during node setup.

### Create the example namespace

The examples use a dedicated namespace called `kubernetes-examples`.

Create it with:

```bash
sudo kubectl apply -f /shared/examples/kubernetes/00-namespace.yaml
```

A namespace separates the example resources from other Kubernetes resources.

### Example 1: A simple Pod

Create the Pod:

```bash
sudo kubectl apply -f /shared/examples/kubernetes/pod/hello-pod.yaml
```

Check its status:

```bash
sudo kubectl get pods -n kubernetes-examples
```

View its output:

```bash
sudo kubectl logs -n kubernetes-examples hello-pod
```

The container prints a greeting and periodically displays its hostname and the current time.

This demonstrates how Kubernetes schedules and runs a container.

### Example 2: A Job

Create the Job:

```bash
sudo kubectl apply -f /shared/examples/kubernetes/job/pi-calculation.yaml
```

Check its status:

```bash
sudo kubectl get jobs -n kubernetes-examples
```

Wait for it to complete:

```bash
sudo kubectl wait \
  --for=condition=complete \
  job/pi-calculation \
  -n kubernetes-examples \
  --timeout=120s
```

View the output:

```bash
sudo kubectl logs -n kubernetes-examples job/pi-calculation
```

The Job runs a Python program that approximates pi using the Leibniz series.

Unlike a continuously running Pod, a Job represents work that should eventually finish.

To run the Job again, delete and recreate it:

```bash
sudo kubectl delete job pi-calculation -n kubernetes-examples

sudo kubectl apply -f /shared/examples/kubernetes/job/pi-calculation.yaml
```

### Example 3: A Deployment and Service

Create the Deployment and Service:

```bash
sudo kubectl apply -f /shared/examples/kubernetes/deployment/web-server.yaml
```

Check the Deployment:

```bash
sudo kubectl get deployments -n kubernetes-examples
```

Check its Pods:

```bash
sudo kubectl get pods -n kubernetes-examples
```

The Deployment requests two replicas of an Nginx web server. Kubernetes will attempt to maintain two running replicas.

Check the Service:

```bash
sudo kubectl get services -n kubernetes-examples
```

The Service provides a stable network endpoint for accessing the web server Pods.

To access the web server from the master, use port forwarding:

```bash
sudo kubectl port-forward \
  -n kubernetes-examples \
  service/web-server \
  8080:8080
```

Keep that command running and open another terminal on the master:

```bash
curl http://localhost:8080
```

You should receive the default Nginx welcome page.

## 6. Cleaning up

Before switching back to Slurm, remove the example workloads.

The simplest way is to delete the entire example namespace:

```bash
sudo kubectl delete namespace kubernetes-examples
```

Check that it has been removed:

```bash
sudo kubectl get namespaces
```

Deleting the namespace removes its Pods, Jobs, Deployments, and Services.

Once all user workloads have been removed, check whether switching modes is safe:

```bash
sudo cluster-mode check
```

If the check succeeds, switch back to Slurm:

```bash
sudo cluster-mode slurm
```

## 7. Running Kubernetes without internet access

The deployed cluster does not have internet access. This does **not** prevent Kubernetes from operating.

Kubernetes itself does not require an internet connection. The nodes communicate over the cluster's internal network, and workloads can run without external connectivity.

However, containers require their images to be available locally or through a registry that the cluster can access.

The example images are:

- `busybox:1.36.1`
- `python:3.12-alpine`
- `nginx:stable-alpine`

During node setup, these images are downloaded and stored in that node's local K3s container image cache.

The example manifests use:

```yaml
imagePullPolicy: IfNotPresent
```

This tells Kubernetes to use the locally cached image when it is available.

**Important considerations:**

- Each node has its own image cache.
- Preparing images on the master does not prepare them on compute nodes.
- New compute nodes automatically prepare the example images as part of their setup.
- If an image is missing from a node and no registry is reachable, a Pod requiring that image cannot start.
- Additional container images must be downloaded while internet access is available, before the cluster is deployed offline.

The cluster can therefore run the prepared Kubernetes examples entirely offline.

## 8. Useful Kubernetes commands

| Command | Description |
|---|---|
| `sudo kubectl get nodes` | List cluster nodes |
| `sudo kubectl get pods` | List Pods in