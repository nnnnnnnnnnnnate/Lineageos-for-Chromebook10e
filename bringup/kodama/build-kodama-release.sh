#!/bin/bash
# End-to-end Kodama 4-SKU release packager (all 4 SKUs in ONE image & zip):
#   sku16 (AUO + OV5695), sku32 (BOE + OV5695),
#   sku272 (AUO + GC5035), sku288 (BOE + GC5035).
#
# Prerequisites (already built on the Linux host):
#   LINUX_SRC          Built Linux 6.18.28-mt81-kukui2 source tree (Image + modules)
#   ANDROID_BUILD_TOP  Built LineageOS 23.2 tree (lunch lineage_kukui-*-userdebug;
#                      m superimage kukui-keep kukui-keep-emmc kukui-menu)
#
# Optional:
#   KERNEL_MODULES_INSTALL  Path containing rebuilt modules (lib/modules/6.18.28-mt81-kukui2),
#                           defaults to $LINUX_SRC/modules-install if present.
#   DEVKEYS                 vboot devkeys (default: /usr/share/vboot/devkeys)
#   DATE_TAG                Output date tag (default: today YYYYMMDD)
#
# Usage:
#   LINUX_SRC=/path/to/linux-6.18.28 \
#   ANDROID_BUILD_TOP=/path/to/lineage-23.2 \
#     bringup/kodama/build-kodama-release.sh /path/to/release-out
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?need output release directory}"
LINUX_SRC="${LINUX_SRC:?set LINUX_SRC to built Linux 6.18.28 tree}"
ANDROID_BUILD_TOP="${ANDROID_BUILD_TOP:?set ANDROID_BUILD_TOP to built LineageOS 23.2 tree}"
PRODUCT_OUT="${PRODUCT_OUT:-$ANDROID_BUILD_TOP/out/target/product/kukui}"
DATE_TAG="${DATE_TAG:-$(date +%Y%m%d)}"
DEVKEYS="${DEVKEYS:-/usr/share/vboot/devkeys}"
IMG_BASENAME="${IMG_BASENAME:-lineage-23.2-kodama-4sku-${DATE_TAG}}"

mkdir -p "$OUT/work" "$OUT/images" "$OUT/release"

echo "== 1/6 Building all 4 Kodama DTBs (host & otg) =="
"$ROOT/bringup/kodama/build-4sku-dtbs.sh" "$OUT/work/dtbs"

echo "== 2/6 Preparing compressed Image.lzma =="
IMAGE_RAW="$LINUX_SRC/arch/arm64/boot/Image"
[[ -f "$IMAGE_RAW" ]] || { echo "missing $IMAGE_RAW" >&2; exit 1; }
lzma -zc -k "$IMAGE_RAW" > "$OUT/work/Image.lzma"

echo "== 3/6 Wrapping USB ramdisk with kukui-keep & modules =="
RAMDISK_CPIO="$(
    ANDROID_BUILD_TOP="$ANDROID_BUILD_TOP" \
    PRODUCT_OUT="$PRODUCT_OUT" \
    KUKUI_KEEP="$PRODUCT_OUT/system/bin/kukui-keep" \
    "$ROOT/device/google/kukui/wrap-ramdisk.sh" \
        "$PRODUCT_OUT/ramdisk.img" "$OUT/work/ramdisk-wrap"
)"
gzip -nc "$RAMDISK_CPIO" > "$OUT/work/ramdisk-usb.gz"

cat > "$OUT/work/usb-cmdline.txt" << 'EOF'
kern_guid=%U cros_secure lsm=landlock,lockdown,yama,loadpin,safesetid,integrity,selinux,bpf console=tty0 loglevel=7 deferred_probe_timeout=30 androidboot.selinux=permissive androidboot.hardware=kukui androidboot.boot_devices=soc/11201000.usb/11200000.usb mem_sleep_default=s2idle
EOF

echo "== 4/6 Packing 4-SKU USB kernel.kpart =="
KERNEL_LZMA="$OUT/work/Image.lzma" \
RAMDISK="$OUT/work/ramdisk-usb.gz" \
CMDLINE_FILE="$OUT/work/usb-cmdline.txt" \
DTB_DIR="$OUT/work/dtbs/dtbs-host" \
DEVKEYS="$DEVKEYS" \
  "$ROOT/bringup/kodama/pack-4sku-kparts.sh" "$OUT/work/kernel.kpart.usb"

echo "== 5/6 Packing 4-SKU eMMC android.kpart & menu.kpart =="
KUKUI_BOARD=kodama \
KODAMA_DTB_DIR="$OUT/work/dtbs" \
KUKUI_KERNEL_FIT="$OUT/work/kernel.kpart.usb" \
DEVKEYS="$DEVKEYS" \
  "$ROOT/bringup/phase4/pack-install-fits.sh" \
    "$OUT/work/install-payload" \
    "$PRODUCT_OUT/system/bin/kukui-keep-emmc" \
    "$PRODUCT_OUT/system/bin/kukui-menu"

echo "== 6/6 Assembling unified 4-SKU release image & zip =="
USB_KPART="$OUT/work/kernel.kpart.usb" \
ANDROID_KPART="$OUT/work/install-payload/android.kpart" \
MENU_KPART="$OUT/work/install-payload/menu.kpart" \
  "$ROOT/bringup/release/build-images.sh" "$OUT/images" "$PRODUCT_OUT/super.img"

IMG_BASENAME="$IMG_BASENAME" \
ANDROID_BUILD_TOP="$ANDROID_BUILD_TOP" \
DATE_TAG="$DATE_TAG" \
  "$ROOT/bringup/release/pack-disk-image.sh" "$OUT/images" "$OUT/release"

"$ROOT/bringup/release/pack-zip.sh" "$OUT/images" "$OUT/release/${IMG_BASENAME}-rawparts.zip"

echo "ALL DONE: Unified 4-SKU outputs in $OUT/release/"
ls -lh "$OUT/release/"
