# tabletop-cluster-setup

This GitHub repository contains setup files for creating a small tabletop datacenter of 5 Raspberry Pi 5 (1 master and 4 compute nodes).

Below are instructions for running the setup. More detailed insructions can be found under `docs`.


## Master node setup

Install the OS (Raspberry Pi OS Lite (64-bit)) on the master-node Raspberry Pi. Make sure to name it master-node (Or change it later using `sudo hostnamectl set-hostname master-node`). Connect it to WiFi.

Install git on the Pi
```bash
sudo apt update
sudo apt install git -y
``` 

Clone the repository
```bash
git clone https://github.com/sandiees/tabletop-cluster-setup.git
``` 

Modify `DEV_CONNECTION="Your-Wi-Fi-Name"` in `scripts/master/configure_wifi_ap.sh` to contain your Wi-Fi name.

Enter the repository and run the master setup
```bash
cd tabletop-cluster-setup
sudo bash setup.sh master
```

The setup will prompt you to enter a password for the Pi-Cluster network.

After the setup finishes it is recommended to reboot the master.

```bash
sudo reboot
```
You can run these checks to make sure that everything works:

| Component | Command |
| :--- | :--- |
| Munge | `munge -n \| unmunge` |
| Slurm controller | `systemctl status slurmctld` |
| Prometheus | `systemctl status prometheus` |
| Node Exporter | `systemctl status prometheus-node-exporter` |
| Grafana | `systemctl status grafana-server` |

You can also check the listening ports:
```bash
sudo ss -tlnp
```


## Rerunning the setup

If you want to rerun the setup, all you have to do is
```bash
git pull
sudo bash setup.sh master
```


## Running the setup on the compute nodes

Install the OS with the same settings as the master, except with a hostname like `compute-node-XX`. Also choose *Use public key authentication* SSH settings with the master's public key, which can be generated with:
```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519
```
Press enter for the prompts. Then display it using
```bash
cat ~/.ssh/id_ed25519.pub
```
Paste the entire printout into the text entry box for *Use public key authentication*.

Flash the SD and plug the compute node into the switch connected to the master.

Before running the setup, you need to enable passwordless sudo. SSH into the compute node
```bash
ssh admin@compute-node-XX.local
```
where `compute-node-XX` is the compute node name.

Run:
```bash
sudo visudo -f /etc/sudoers.d/admin
```

Add this line:
```
admin ALL=(ALL) NOPASSWD: ALL
```
Save and exit.

Set the correct permissions:
```bash
sudo chmod 0440 /etc/sudoers.d/admin
```

Now, on the master:
```bash
sudo bash scripts/master/add_compute_node.sh compute-node-XX
```
where `compute-node-XX` is the compute node name.


## Slurm and Kubernetes

Both Slurm and Kubernetes are now both installed on the cluster, but they are intentionally left disabled, and should not currently be run at the same time. You can enable/switch between Slurm and Kubernetes with
```bash
sudo cluster-mode slurm
```
and
```bash
sudo cluster-mode kubernetes
```

For more information about switching between Slurm and Kubernetes, see [Cluster Mode Switcher](cluster-mode.md).


## Additional setup

Please check out `user-management`, `modulefiles`, `examples` and `docs` for additional setup and customisation.