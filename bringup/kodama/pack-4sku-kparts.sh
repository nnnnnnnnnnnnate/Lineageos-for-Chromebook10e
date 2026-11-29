#!/bin/bash
# Pack 4-SKU ChromeOS signed FIT kpart images for Kodama (sku16, sku32, sku272, sku288).
# Each configuration carries an explicit `compatible = "google,kodama-sku<N>"` so
# Depthcharge selects the matching hardware DTB from CBI sku-id automatically.
#
# Required env vars:
#   KERNEL_LZMA   Compressed Image.lzma kernel payload
#   RAMDISK       Initramfs cpio.gz (USB or eMMC variant)
#   CMDLINE_FILE  Kernel command line file (with usb vs mmc boot_devices)
#   DTB_DIR       Directory containing mt8183-kukui-kodama-sku{16,32,272,288}.dtb
#
# Optional env vars:
#   DEVKEYS       vboot devkeys directory (default: /usr/share/vboot/devkeys)
#
# Usage:
#   KERNEL_LZMA=... RAMDISK=... CMDLINE_FILE=... DTB_DIR=.../dtbs-host \
#     bringup/kodama/pack-4sku-kparts.sh /path/to/kernel.kpart
set -euo pipefail

DEST="${1:?need output kpart path}"
KERNEL_LZMA="${KERNEL_LZMA:?set KERNEL_LZMA}"
RAMDISK="${RAMDISK:?set RAMDISK}"
CMDLINE_FILE="${CMDLINE_FILE:?set CMDLINE_FILE}"
DTB_DIR="${DTB_DIR:?set DTB_DIR}"
DEVKEYS="${DEVKEYS:-/usr/share/vboot/devkeys}"
SKUS="sku16 sku32 sku272 sku288"

for tool in mkimage futility dtc fdtget python3; do
    command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }
done
[[ -f "$KERNEL_LZMA" && -f "$RAMDISK" && -f "$CMDLINE_FILE" ]] || {
    echo "missing kernel/ramdisk/cmdline input" >&2
    exit 1
}

work=$(mktemp -d /tmp/kodama-fit.XXXXXX)
trap 'rm -rf "$work"' EXIT

cp "$KERNEL_LZMA" "$work/kernel.lzma"
cp "$RAMDISK" "$work/ramdisk.gz"
cp "$CMDLINE_FILE" "$work/cmdline.txt"

for s in $SKUS; do
    dtb="$DTB_DIR/mt8183-kukui-kodama-$s.dtb"
    [[ -f "$dtb" ]] || { echo "missing DTB: $dtb" >&2; exit 1; }
    compat=$(fdtget "$dtb" / compatible 2>/dev/null || true)
    [[ "$compat" == *"google,kodama-$s"* ]] || {
        echo "$dtb compatible ($compat) does not match google,kodama-$s" >&2
        exit 1
    }
    cp "$dtb" "$work/$s.dtb"
done

cat > "$work/kernel.its" << 'EOF'
/dts-v1/;

/ {
    description = "LineageOS 23.2 Kernel FIT with all 4 Kodama SKU DTBs";
    #address-cells = <1>;
    images {
        kernel-1 {
            description = "Kernel Image";
            data = /incbin/("kernel.lzma");
            type = "kernel_noload";
            arch = "arm64";
            os = "linux";
            compression = "lzma";
            load = <0>;
            entry = <0>;
            hash-1 { algo = "crc32"; };
        };
        fdt-1 {
            description = "mt8183-kukui-kodama-sku16";
            data = /incbin/("sku16.dtb");
            type = "flat_dt";
            arch = "arm64";
            compression = "none";
            hash-1 { algo = "crc32"; };
        };
        fdt-2 {
            description = "mt8183-kukui-kodama-sku32";
            data = /incbin/("sku32.dtb");
            type = "flat_dt";
            arch = "arm64";
            compression = "none";
            hash-1 { algo = "crc32"; };
        };
        fdt-3 {
            description = "mt8183-kukui-kodama-sku272";
            data = /incbin/("sku272.dtb");
            type = "flat_dt";
            arch = "arm64";
            compression = "none";
            hash-1 { algo = "crc32"; };
        };
        fdt-4 {
            description = "mt8183-kukui-kodama-sku288";
            data = /incbin/("sku288.dtb");
            type = "flat_dt";
            arch = "arm64";
            compression = "none";
            hash-1 { algo = "crc32"; };
        };
        ramdisk-1 {
            description = "unavailable";
            data = /incbin/("ramdisk.gz");
            type = "ramdisk";
            arch = "arm64";
            os = "linux";
            compression = "none";
            hash-1 { algo = "crc32"; };
        };
    };
    configurations {
        default = "conf-1";
        conf-1 {
            description = "mt8183-kukui-kodama-sku16";
            kernel = "kernel-1";
            fdt = "fdt-1";
            ramdisk = "ramdisk-1";
            loadables = "kernel-1";
            compatible = "google,kodama-sku16";
        };
        conf-2 {
            description = "mt8183-kukui-kodama-sku32";
            kernel = "kernel-1";
            fdt = "fdt-2";
            ramdisk = "ramdisk-1";
            loadables = "kernel-1";
            compatible = "google,kodama-sku32";
        };
        conf-3 {
            description = "mt8183-kukui-kodama-sku272";
            kernel = "kernel-1";
            fdt = "fdt-3";
            ramdisk = "ramdisk-1";
            loadables = "kernel-1";
            compatible = "google,kodama-sku272";
        };
        conf-4 {
            description = "mt8183-kukui-kodama-sku288";
            kernel = "kernel-1";
            fdt = "fdt-4";
            ramdisk = "ramdisk-1";
            loadables = "kernel-1";
            compatible = "google,kodama-sku288";
        };
    };
};
EOF

mkdir -p "$(dirname "$DEST")"
(cd "$work" && mkimage -D "-I dts -O dtb -p 2048" -f kernel.its image.itb)
dd if=/dev/zero of="$work/bootloader.bin" bs=4096 count=1 status=none
futility vbutil_kernel --pack "$DEST" \
    --keyblock "$DEVKEYS/kernel.keyblock" \
    --signprivate "$DEVKEYS/kernel_data_key.vbprivk" \
    --version 1 \
    --vmlinuz "$work/image.itb" \
    --bootloader "$work/bootloader.bin" \
    --config "$work/cmdline.txt" \
    --arch arm

futility vbutil_kernel --verify "$DEST" >/dev/null
bytes=$(stat -c %s "$DEST")
[[ "$bytes" -le $((32 * 1024 * 1024)) ]] || { echo "$DEST exceeds 32 MiB ($bytes)" >&2; exit 1; }

python3 - "$DEST" << 'PY'
import sys
data = open(sys.argv[1], "rb").read()
for s in (b"google,kodama-sku16", b"google,kodama-sku32", b"google,kodama-sku272", b"google,kodama-sku288"):
    assert s in data, f"missing compatible {s!r} in FIT kpart"
PY
echo "OK $DEST ($bytes bytes, 4 Kodama SKUs verified)"
