#!/bin/bash
# Install the HIK 1080P (2bdf:0280) webcam fix via DKMS. Run with sudo.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo: sudo ./install.sh" >&2; exit 1; }
cd "$(dirname "$(readlink -f "$0")")"
NAME=hik-uvc VER=1.0 K=$(uname -r)

# Dependencies
if command -v apt-get >/dev/null; then
	apt-get install -y dkms curl build-essential "linux-headers-$K"
elif command -v dnf >/dev/null; then
	# dkms pulls kernel-devel-matched -> newest kernel-core; also pull the rest of that kernel so it boots complete
	dnf install -y dkms curl gcc make "kernel-devel-$K" kernel kernel-modules kernel-modules-extra
elif command -v pacman >/dev/null; then
	pacman -S --needed --noconfirm dkms curl base-devel linux-headers
else
	echo "Unknown distro: install dkms, curl, a C compiler and headers for $K, then rerun." >&2
fi
[ -d "/lib/modules/$K/build" ] || { echo "Kernel headers for $K not found." >&2; exit 1; }

# Video: patched uvcvideo, rebuilt by DKMS for every new kernel
dkms remove "$NAME/$VER" --all >/dev/null 2>&1 || true
rm -rf "/usr/src/$NAME-$VER"
install -d "/usr/src/$NAME-$VER"
install -m644 dkms.conf "/usr/src/$NAME-$VER/"
install -m755 fetch-and-patch.sh "/usr/src/$NAME-$VER/"
for k in $(ls /lib/modules); do   # every installed kernel that has headers, incl. one dnf just pulled in
	[ -d "/lib/modules/$k/build" ] && dkms install "$NAME/$VER" -k "$k"
done

# Fedora's dkms installs into extra/, which loses to a stock driver added later (e.g. a new
# kernel-modules package); make the patched module always win.
if ls /lib/modules/*/extra/uvcvideo.ko* >/dev/null 2>&1; then
	echo 'override uvcvideo * extra' > /etc/depmod.d/hik-uvc.conf
	for k in $(ls /lib/modules); do [ -d "/lib/modules/$k/kernel" ] && depmod -a "$k"; done
fi

# Audio: the same 1 ms delay already exists in snd-usb-audio, just switch it on
if modinfo -p snd-usb-audio 2>/dev/null | grep -q 'quirk_flags.*quirkp'; then
	OPT='options snd-usb-audio quirk_flags=2bdf:0280:ctl_msg_delay_1m'   # kernel >= 6.18
else
	OPT='options snd-usb-audio vid=0x2bdf pid=0x0280 quirk_flags=0x200' # older: slot 0 = HIK, bit 9 = CTL_MSG_DELAY_1M
fi
echo "$OPT" > /etc/modprobe.d/hik-webcam.conf
echo
echo "Installed: $(modinfo -n uvcvideo)"
echo "Reboot, then plug in the camera."
