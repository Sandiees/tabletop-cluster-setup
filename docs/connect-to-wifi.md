# Connect to WiFi

This is a quick guide on how to connect your Raspberry Pi to Wi-Fi using the terminal.

First, turn on WiFi for the Raspberry Pi.
```bash
sudo nmcli radio wifi on
```

Then you can list all available networks.
```bash
nmcli dev wifi list
```

Now you are free to connect to any WiFi of your choosing that is available in the list, but keep in mind that some WiFi networks require you to use an external window in order to log in, which might not work without a desktop. Also make sure that the Wi-Fi you use allows for SSH connections.

Most networks can be connected to using
```bash
sudo nmcli --ask dev wifi connect <wifi-name>
```

If you experience any issues, visit the [official Raspberry Pi documentation](https://www.raspberrypi.com/documentation/computers/configuration.html#connect-to-wireless). 