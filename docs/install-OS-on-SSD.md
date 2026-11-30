# Install OS on SSD

The master will be booting and running from an NVMe SSD, but to install the operating system without additional external hardware we will temporarily boot it from a MicroSD, and then install the operating system directly on the Raspberry Pi itself. If you have an NVMe adapter and can connect the SSD directly to your computer you can install the OS directly on the SSD


## Raspberry PI Imager Software

Use the official [Raspberry Pi Imager](https://www.raspberrypi.com/software/) software to make sure that the OS will be safely installed. When downloading this software, *remember to check that it is compatible with the OS on your computer*.


## Install the OS on a MicroSD Card

Since the OS on this MicroSD card will only be used temporarily, and not on the final datacenter, we can install the desktop version for ease of use.

Start by connecting a MicroSD card to your computer using an adapter. Make sure to check that you can see the MicroSD card in your file explorer.

Start the Raspberry PI Imager. Navigate through the Imager and choose the following settings:
- Raspberry Pi 5
- Raspberry Pi OS (64-bit)
- Storage: *Choose your MicroSD card*
- Customisation
    - **Hostname**: pi5-installer
    - **Localisation**:  
        - National capital
        - time-zone
        - keyboard layout
    - **User**: 
        - Username: admin
        - Password: admin123
        *Make sure to remember the username and password if you use something else*
    - **WiFi**
        - Open Network: *Check this box*
        - SSID: *Leave empty*
        - hidden SSID: *Leave this unchecked*
    - Remote access
        - Enable SSH: \textit{Turn this on}
        - Use password authentication
    - Raspberry Pi Connect: *Leave * `Enable Raspberry Pi Connect` *switched off* 

Write: After double checking the configuration, proceed to the OS-writing by clicking on `Write` and `I understand, erase and write`. *Note that this will erase everything on the microSD card, so make sure that you **do not** have anything you want to keep on the microSD.*

Wait until the process bar has reached the end, then click `Finish` when done. Before unplugging the MicroSD make sure is is ejected.


## Boot with MicroSD
Make sure that the Raspberry Pi is disconnected from any power, then insert the microSD. Connect a monitor and keyboard, then connect the power supply.

Once the temporary OS is booted, check that the SSD can be detected
```bash
lsblk
```

You should see something like this:
```
NAME        MAJ:MIN RM   SIZE RO TYPE MOUNTPOINTS
loop0       7:0      0     2G  0 loop
mmcblk0     179:0    0  59.7G  0 disk
|-mmcblk0p1 179:1    0   512M  0 part /boot/firmware
|-mmcblk0p2 179:2    0  59.2G  0 part /
zram0       254:0    0     2G  0 disk [SWAP]
nvme0n1     259:0    0 931.5G  0 disk
```

where `mmcblk0` is your MicroSD card (currently running the OS) and `nvme0n1` is your NVMe SSD connected through the M.2 HAT+.


## Connect to WiFi

The Raspberry Pi needs to be connected to WiFi to be able to download the OS. Click on the network connection icon in the top right on the desktop. Turn in Wireless LAN. Connect to a WiFi.


## Write Raspberry Pi OS Lite to the SSD
Open the Raspberry Pi Imager application by clicking on the raspberry icon in the top left corner, then *accessories* and then *Raspberry Pi Imager*. Log in with your password.

Click on `Raspberry Pi 5`, then click `NEXT`. Click on `Raspberry Pi OS (other)` and then choose `Raspberry Pi OS Lite (64-bit)` to get the headless version without a desktop. Click on `NEXT` to proceed to choosing the storage. 

Uncheck the `Exclude system drives` box and then click `SHOW SYSTEM DRIVES`. Choose your SSD, in our case this is called `KINGSTON SNV3SM31T0`. In the next view, type the name shown above the text entry. This is to make sure that you understand that you will lose any data that is stored on the SSD.

In the customization section, enter the following information, or change it to fit your application:
- Hostname: master-node
- Localisation:
    - Capital city: Stockholm (Sweden)
    - Time zone: Europe/Stockholm
    - Keyboard layout: se
- User
    - Username: admin
    - Password: password123
    - Confirm password: password123\\
    *We recommend you to create a new, safe password. Just make sure to remember it.*
- WiFi: Choose `OPEN NETWORK`. Leave `SSID` empty, and `Hidden SSID` unchecked.
- Remote access: Switch the `Enable SSH` on, and for `Authentication mechanism` choose `Use password authentication`.
Raspberry Pi Connect: Leave `Enable Raspberry Pi Connect` switched off.


Under the `Writing` tab, double check the configuration. Proceed to the OS-writing by clicking on `WRITE` and click on `I UNDERSTAND, ERASE AND WRITE`. Wait for the the process to finish, then press `FINISH`.

Then shut down the Pi, either with the raspberry in the top left corner, or with the terminal
```bash
sudo shutdown -h now 
```
   
Wait until it has fully shut down, then unplug the power supply and remove the MicroSD card. The next time the Pi is supplied with power it will boot from the SSD.