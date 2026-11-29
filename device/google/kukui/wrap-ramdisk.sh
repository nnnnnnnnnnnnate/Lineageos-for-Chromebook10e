#!/bin/sh
# Put kukui-keep in front of Android's init and add the early modules.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BUILD_TOP=${ANDROID_BUILD_TOP:-}
PRODUCT_OUT=${PRODUCT_OUT:-${BUILD_TOP:+$BUILD_TOP/out/target/product/kukui}}
if [ -z "$PRODUCT_OUT" ]; then
    echo "set ANDROID_BUILD_TOP or PRODUCT_OUT" >&2
    exit 1
fi
RAMDISK=${1:-$PRODUCT_OUT/ramdisk.img}
WORKDIR=${2:-/tmp/kukui-ramdisk}
KEEP=${KUKUI_KEEP:-$PRODUCT_OUT/system/bin/kukui-keep}
MODS=${KUKUI_RAMDISK_MODS:-$ROOT/prebuilt/6.18.28-mt81-kukui2}
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR/root"
cd "$WORKDIR"
if xz -t "$RAMDISK" 2>/dev/null; then
    xz -dc "$RAMDISK" > ramdisk.cpio
elif gzip -t "$RAMDISK" 2>/dev/null; then
    gzip -dc "$RAMDISK" > ramdisk.cpio
elif lz4 -t "$RAMDISK" 2>/dev/null; then
    lz4 -dc "$RAMDISK" > ramdisk.cpio
else
    cp "$RAMDISK" ramdisk.cpio
fi
cd root
cpio -id < ../ramdisk.cpio || true
if [ ! -f init ]; then
    echo "ramdisk has no init" >&2
    exit 1
fi
if [ ! -f "$KEEP" ]; then
    echo "missing $KEEP" >&2
    exit 1
fi
mv init init.android
cp "$KEEP" init
cp "$ROOT/kukui-wifi-reprobe.sh" kukui-wifi-reprobe.sh
chmod 755 kukui-wifi-reprobe.sh
mkdir -p lib/modules/6.18.28-mt81-kukui2
cp "$MODS/"*.ko "$MODS/modules.dep" "$MODS/modules.load" lib/modules/6.18.28-mt81-kukui2/
chmod 755 init init.android
find . -print0 | cpio --null -o -H newc > "$WORKDIR/ramdisk-wrapped.cpio"
echo "$WORKDIR/ramdisk-wrapped.cpio"
