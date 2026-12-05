# HIK 1080P USB webcam fix for Linux (2bdf:0280)

Makes the **HIK 1080P USB CAMERA** (USB ID `2bdf:0280`) work on Linux machines with
USB 3 (xHCI) ports, until the fix lands in your distribution's kernel.

**Quick start**

```bash
git clone https://github.com/Senuth2004/hik-uvc-webcam-fix.git
cd hik-uvc-webcam-fix && sudo ./install.sh
# reboot, then plug in the camera
```

> **Credit:** the fix is the work of **Kuangyi Chiang**, who found the cause and posted
> the kernel patches. This repository only packages that idea so it can be installed
> today. All credit for the diagnosis and the fix goes to the original author.
>
> - uvcvideo patch, *"media: uvcvideo: Add UVC_QUIRK_CTL_MSG_DELAY_1M for HIK camera"*
>   (2026-10-29), with review by Hans de Goede and Michal Pecio:
>   <https://lists.openwall.net/linux-kernel/2026/10/29/1439>,
>   <https://lists.openwall.net/linux-kernel/2026/11/03/146>,
>   <https://lists.openwall.net/linux-kernel/2026/11/05/1409>
> - ALSA patch, *"ALSA: usb-audio: Add delay quirk for HIK camera"*:
>   <https://lists.openwall.net/linux-kernel/2026/10/29/259>
> - Earlier xHCI investigation: <https://lkml.iu.edu/2609.1/14142.html>
>
> As of December 2026 these patches are not yet merged upstream.

## Symptoms

- `lsusb` shows the camera, but apps (Kamoso, Cheese, guvcview, browsers) freeze or show nothing.
- The video interfaces show `Driver=[none]` in `lsusb -t`, or the camera appears but never streams.
- `journalctl -k` shows errors such as:

```
Failed to query (GET_CUR) UVC probe control : -32 (exp. 26).
Failed to set UVC probe control : -110 (exp. 26).
Failed to set UVC probe control : -71 (exp. 26).
Failed to initialize the device (-5).
```

## Cause

The camera can't handle USB control requests sent back-to-back. Older EHCI (USB 2)
controllers naturally leave about 1 ms between requests; xHCI controllers don't, so the
camera times out. The fix waits 1 ms after each control request to this camera, in
both the video driver (`uvcvideo`) and the audio driver (`snd-usb-audio`). The patch
author found that both are needed.

## Install

Works on Ubuntu/Kubuntu/Debian, Fedora and Arch-based distributions with kernel 6.8 or newer.

```bash
git clone https://github.com/Senuth2004/hik-uvc-webcam-fix.git
cd hik-uvc-webcam-fix
sudo ./install.sh
```

Reboot, then plug in the camera.

What `install.sh` does:

1. Installs `dkms`, `curl`, a compiler, and the headers for your running kernel.
2. Registers a DKMS module that downloads the `uvcvideo` source for your kernel version
   from kernel.org, adds the 1 ms delay for `2bdf:0280` only, builds it, and installs it.
   DKMS rebuilds it automatically when your kernel updates (this needs internet access).
3. Writes `/etc/modprobe.d/hik-webcam.conf` to switch on the existing 1 ms delay flag in
   `snd-usb-audio` for this camera (no rebuild needed).

Other cameras are not affected: the delay only applies to `2bdf:0280`.

### Secure Boot (common on Kubuntu/Ubuntu)

With Secure Boot on, the kernel only loads signed modules. On Ubuntu, DKMS signs the module
with a local key (MOK). The first time, the installer may ask you to set a password. On
the next reboot a blue **MOK Management** screen appears: choose *Enroll MOK*, then
*Continue*, then enter that password. If you skip it, the module won't load.

Check the state with `mokutil --sb-state`.

## Check that it works

```bash
modinfo -n uvcvideo                 # should point into .../updates/dkms/
v4l2-ctl --list-devices             # HIK 1080P USB CAMERA should be listed
journalctl -k -b | grep -i uvc      # no "Failed to ... probe control" errors
```

### Choppy video?

Choose **MJPG** in your camera app. Over USB 2.0 this camera can only send uncompressed
YUYV at 10 fps (720p) or 7 fps (1280×960); MJPG gives 30 fps up to 1080p.

## Troubleshooting

| Problem | What to do |
|---|---|
| `modinfo -n uvcvideo` still points to the stock `kernel/...` driver | Reboot. If it's still the stock path, run `sudo dkms status` and check that `hik-uvc/1.0` shows `installed` for your kernel. |
| `Key was rejected by service` or `Required key not available` | Secure Boot is blocking the module. Enroll the DKMS key (see [Secure Boot](#secure-boot-common-on-kubuntuubuntu)); you can start enrollment again with `sudo update-secureboot-policy --enroll-key` (Ubuntu) and reboot. |
| DKMS build fails after a kernel update | The build downloads source from kernel.org, so check your internet connection, then run `sudo dkms install hik-uvc/1.0 -k $(uname -r)`. |
| Build says the kernel already contains the HIK fix | Your distribution has shipped the upstream fix. Run `sudo ./uninstall.sh`. |
| `device descriptor read/64, error -110` when plugging in | This happens before the camera driver loads, so this fix can't help. Unplug and replug the camera, or try another port. |
| Video works but is choppy | Pick MJPG in the app (see [Choppy video?](#choppy-video)). |

When reporting an issue, include the output of:

```bash
uname -r; lsusb -d 2bdf:0280; lsusb -t; sudo dkms status
journalctl -k -b | grep -iE 'uvc|2bdf|usb 1-'
```

## Uninstall

```bash
sudo ./uninstall.sh
```

Then reboot. Once your distribution ships a kernel with the upstream fix, the build step
detects it and refuses to install, and you should uninstall this package.

## Files

| File | Purpose |
|---|---|
| `install.sh` / `uninstall.sh` | Install or remove the fix |
| `fetch-and-patch.sh` | Downloads the `uvcvideo` source for a kernel version and applies the delay (used by DKMS) |
| `dkms.conf` | DKMS package definition |
| `upstream/uvcvideo-add-CTL_MSG_DELAY_1M-quirk.patch` | The upstream-style quirk patch as applied to Fedora's 7.3.6 kernel, for reference. Reconstructed from the posted v1; see the thread for the author's exact text. |

This repository applies the delay with a device-ID check instead of a new quirk bit, so it
can be applied to many kernel versions without conflicting with quirk bits that upstream
adds later. The behaviour is the same.

## Tested

- Fedora 44, kernel 7.3.6-200.fc44, Dell Inspiron 15 3511, Intel Tiger Lake xHCI `8086:a0ed`:
  works, MJPG 1080p at ~30 fps.
- Other distributions: the source download and patch step were checked against kernel
  6.8, 6.17 and 7.3 sources, but the full install hasn't been tested on them yet.
  Please open an issue with your distribution, kernel version and the result.

## Contributing

If you tried this on another distribution or USB controller, please open an issue saying
whether it worked, with your distribution, `uname -r`, and your USB controller
(`lspci -nn | grep -i usb`). Results from more USB controllers also help the upstream
patch get merged.

## License

GPL-2.0, the same as the Linux kernel code it modifies.
