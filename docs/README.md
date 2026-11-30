# Recommended Installation order

This page gives a recommended order to do the setup

1. Connect the hardware
    - Active coolers on all the Raspberry Pis
    - M.2 Hat+ on the master node (Instructions [here](https://www.raspberrypi.com/documentation/accessories/m2-hat-plus.html#standard-installation))
    - SSD on the master node
    - Install the Raspberry Pis into your rack

2. Install the OS on the SSD (read more in [`install-OS-on-SSD.md`](https://github.com/Sandiees/tabletop-cluster-setup/blob/main/docs/install-OS-on-SSD.md))

3. Connect the master to Wi-Fi (alternatively, this can sometimes be done while flashing the OS). SSH into the master from your computer.

4. Plug the master into the switch.

5. Run the setup on the master (read more on the [front page](https://github.com/Sandiees/tabletop-cluster-setup)).

6. Run the setup on the compute nodes from the master (read more on the [front page](https://github.com/Sandiees/tabletop-cluster-setup)).

7. Run the account creation (read more in [`user management`](https://github.com/Sandiees/tabletop-cluster-setup/tree/main/user-management)).


# Maintaining the cluster

The setup can be re-run at any time. Some settings persist, and some are reset.

User accounts have to be deleted manually, read more in [`user management`](https://github.com/Sandiees/tabletop-cluster-setup/tree/main/user-management).