
# Kubernetes examples

These examples demonstrate how to run applications and computational
tasks using Kubernetes on the Raspberry Pi cluster.

All examples use publicly available container images and are ready
to run without building or configuring any images.

## Prerequisites

- The cluster must be in Kubernetes mode.
- The Kubernetes nodes must be Ready.
- You must have access to the cluster using `kubectl`.

Check the cluster:

```bash
kubectl get nodes
```

All available nodes should show `Ready`.

## 1. Create the examples namespace

Create the namespace used by these examples:

```bash
kubectl apply -f /shared/examples/kubernetes/00-namespace.yaml
```

## 2. Run the Pod example

A Pod is the smallest deployable unit in Kubernetes.

```bash
kubectl apply -f /shared/examples/kubernetes/pod/hello-pod.yaml
```

Inspect the Pod:

```bash
kubectl get pods -n kubernetes-examples -o wide
```

Read its output:

```bash
kubectl logs -n kubernetes-examples hello-pod
```

## 3. Run the Job example

A Job runs a task until it completes.

```bash
kubectl apply -f /shared/examples/kubernetes/job/pi-calculation.yaml
```

Check its status:

```bash
kubectl get jobs -n kubernetes-examples
```

Read its output:

```bash
kubectl logs -n kubernetes-examples job/pi-calculation
```

To run the Job again, delete the previous one first:

```bash
kubectl delete job pi-calculation -n kubernetes-examples
kubectl apply -f /shared/examples/kubernetes/job/pi-calculation.yaml
```

## 4. Run the Deployment example

A Deployment manages a specified number of replicas of an application.

```bash
kubectl apply -f /shared/examples/kubernetes/deployment/web-server.yaml
```

Inspect the Deployment and Pods:

```bash
kubectl get deployments -n kubernetes-examples
kubectl get pods -n kubernetes-examples -o wide
```

A Service provides a stable network endpoint for accessing the application:

```bash
kubectl get services -n kubernetes-examples
```

Forward a local port to the web server:

```bash
kubectl port-forward \
    -n kubernetes-examples \
    service/web-server 8080:8080
```

In another terminal, test the server:

```bash
curl http://localhost:8080
```

Stop port forwarding with `Ctrl+C`.

## 5. Clean up

Delete all resources created by these examples:

```bash
kubectl delete namespace kubernetes-examples
```

This removes the namespace and everything inside it.

## Important notes

- Kubernetes runs containers using container images. Unlike Slurm, students do not directly submit shell scripts to a compute node.
- The container image determines the software and environment available to the task.
- Kubernetes decides which available node runs each Pod.
- A Pod may be restarted or replaced if it fails.
- Jobs are intended for tasks that eventually finish.
- Deployments are intended for applications that should keep running.
- Services provide stable network access to applications.
- The examples are administrator-managed. Copy them to your own directory before modifying them.
- Be considerate of other students when requesting CPU and memory resources.
