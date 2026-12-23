#!/bin/bash
# Remove the HIK webcam fix and go back to the distro's uvcvideo driver.
set -eu
[ "$(id -u)" = 0 ] || { echo "Run with sudo: sudo ./uninstall.sh" >&2; exit 1; }
dkms remove hik-uvc/1.0 --all || true
rm -rf /usr/src/hik-uvc-1.0 /etc/modprobe.d/hik-webcam.conf /etc/depmod.d/hik-uvc.conf
for k in $(ls /lib/modules); do [ -d "/lib/modules/$k/kernel" ] && depmod -a "$k"; done
echo "Removed. Reboot to load the stock driver."
