#!/bin/bash
# Download the upstream uvcvideo source matching a kernel release and add the
# 1 ms control-request delay for the HIK 1080P camera (2bdf:0280).
# Usage: fetch-and-patch.sh <kernel-release> <output-dir>
set -euo pipefail
KREL=${1:?kernel release, e.g. $(uname -r)}
OUT=${2:?output directory}

# 7.3.6-200.fc44.x86_64 -> v7.3.6 ; 6.17.0-8-generic -> v6.17 (no v6.17.0 tag upstream)
[[ $KREL =~ ^([0-9]+)\.([0-9]+)(\.([0-9]+))? ]] || { echo "Cannot parse kernel release '$KREL'" >&2; exit 1; }
TAG=v${BASH_REMATCH[1]}.${BASH_REMATCH[2]}
[[ -n ${BASH_REMATCH[4]} && ${BASH_REMATCH[4]} != 0 ]] && TAG+=.${BASH_REMATCH[4]}
BASE="https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/media/usb/uvc"

mkdir -p "$OUT"
get() { curl -fsSL --retry 3 -o "$OUT/$1" "$BASE/$1?h=$TAG" || { echo "Download of $1 ($TAG) failed" >&2; exit 1; }; }
echo "Fetching uvcvideo source for $TAG"
get Makefile
get uvcvideo.h
for o in $(sed -n 's/\\$//; s/.*:=//; s/.*+=//; /\.o/p' "$OUT/Makefile" | tr ' \t' '\n' | grep '^uvc.*\.o$' | grep -vx uvcvideo.o); do
	get "${o%.o}.c"
done

if grep -qi '0x2bdf' "$OUT/uvc_driver.c"; then
	echo "This kernel ($TAG) already contains the HIK fix; nothing to do." >&2
	exit 2
fi

V=$OUT/uvc_video.c
grep -q '^static int __uvc_query_ctrl(struct uvc_device \*dev' "$V" || { echo "__uvc_query_ctrl not found in $TAG; unsupported kernel" >&2; exit 1; }
# Rename the original and add a wrapper right after it, so every control request
# (including the streaming probe/commit) goes through the delay.
awk '
/^static int __uvc_query_ctrl\(struct uvc_device \*dev/ { sub(/__uvc_query_ctrl\(/, "__uvc_query_ctrl_raw("); inside = 1 }
{ print }
inside && /^}/ {
	inside = 0
	print ""
	print "/*"
	print " * HIK 1080P camera (2bdf:0280) times out on back-to-back control requests"
	print " * over xHCI. Based on the UVC_QUIRK_CTL_MSG_DELAY_1M patch by Kuangyi Chiang."
	print " */"
	print "static int __uvc_query_ctrl(struct uvc_device *dev, u8 query, u8 unit,"
	print "\t\t\tu8 intfnum, u8 cs, void *data, u16 size, int timeout)"
	print "{"
	print "\tint ret = __uvc_query_ctrl_raw(dev, query, unit, intfnum, cs, data,"
	print "\t\t\t\t\tsize, timeout);"
	print ""
	print "\tif (le16_to_cpu(dev->udev->descriptor.idVendor) == 0x2bdf &&"
	print "\t    le16_to_cpu(dev->udev->descriptor.idProduct) == 0x0280)"
	print "\t\tusleep_range(1000, 2000);"
	print "\treturn ret;"
	print "}"
}' "$V" > "$V.new" && mv "$V.new" "$V"
grep -q '__uvc_query_ctrl_raw(dev, query' "$V" || { echo "Patching uvc_video.c failed" >&2; exit 1; }
echo "Patched source ready in $OUT"
