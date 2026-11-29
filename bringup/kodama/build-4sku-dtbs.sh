#!/bin/bash
# Build all 4 Kodama (Lenovo Chromebook 10e) DTBs from a Linux 6.18.28 tree
# with Kodama Android/camera additions and external display (DPI0) disabled.
#
# Outputs:
#   <out>/dtbs-host/mt8183-kukui-kodama-sku{16,32,272,288}.dtb  (dr_mode="host", USB boot)
#   <out>/dtbs-otg/mt8183-kukui-kodama-sku{16,32,272,288}.dtb   (dr_mode="otg",  eMMC boot)
#
# Usage:
#   LINUX_SRC=/path/to/linux-6.18.28 bringup/kodama/build-4sku-dtbs.sh /path/to/out
set -euo pipefail

LINUX_SRC="${LINUX_SRC:?set LINUX_SRC to a linux-6.18.28 source tree}"
OUT="${1:?need an output directory}"
KODAMA_DIR="$(cd "$(dirname "$0")" && pwd)"

command -v cpp >/dev/null || { echo "cpp is required" >&2; exit 1; }
command -v dtc >/dev/null || { echo "dtc is required" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }

DTS_DIR="$LINUX_SRC/arch/arm64/boot/dts/mediatek"
[[ -d "$DTS_DIR" ]] || { echo "missing DTS directory: $DTS_DIR" >&2; exit 1; }

mkdir -p "$OUT/dtbs-host" "$OUT/dtbs-otg"
work=$(mktemp -d /tmp/kodama-4sku-dtbs.XXXXXX)
trap 'rm -rf "$work"' EXIT

build_one() {
    local sku="$1" expected_panel="$2" cam_dtsi="$3" expected_cam="$4"
    local base_dts="$DTS_DIR/mt8183-kukui-kodama-$sku.dts"
    [[ -f "$base_dts" ]] || { echo "missing $base_dts" >&2; exit 1; }

    # Concatenate base upstream SKU DTS + Kodama camera/no-extdisp fragment.
    cat "$base_dts" > "$work/mt8183-kukui-kodama-$sku.combined.dts"
    printf '\n#include "%s/%s"\n' "$KODAMA_DIR" "$cam_dtsi" >> "$work/mt8183-kukui-kodama-$sku.combined.dts"

    cpp -nostdinc \
        -I "$KODAMA_DIR" \
        -I "$LINUX_SRC/include" \
        -I "$LINUX_SRC/arch/arm64/boot/dts" \
        -I "$LINUX_SRC/arch/arm64/boot/dts/mediatek" \
        -I "$LINUX_SRC/scripts/dtc/include-prefixes" \
        -undef -D__DTS__ -x assembler-with-cpp \
        -o "$work/$sku.pre.dts" "$work/mt8183-kukui-kodama-$sku.combined.dts"

    local host_dtb="$OUT/dtbs-host/mt8183-kukui-kodama-$sku.dtb"
    dtc -I dts -O dtb -o "$host_dtb" "$work/$sku.pre.dts"

    # Keep eMMC DTB ssusb dr_mode = "host" (identical to ChromeOS recovery
    # fdt-6..9.dts). Switching ssusb to "otg" + "usb-role-switch" breaks USB
    # host / flash-drive enumeration because cros-ec-typec's connector node
    # lacks a usb-role-switch graph link (cros_typec_probe gets role_sw=NULL)
    # and Android USB gadget is disabled (vendor.usb.configfs=0), leaving
    # mtu3 stuck in USB_ROLE_NONE without VBUS/host enumeration.
    dtc -I dtb -O dts -o "$work/$sku.decompiled.dts" "$host_dtb" 2>/dev/null
    python3 - "$work/$sku.decompiled.dts" << 'PY'
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
assert t.count('\t\tdr_mode = "host";') == 1, (
    f"expected 1 dr_mode = host in {p}, got {t.count(chr(9)*2 + 'dr_mode = \"host\";')}"
)
PY
    local otg_dtb="$OUT/dtbs-otg/mt8183-kukui-kodama-$sku.dtb"
    cp "$host_dtb" "$otg_dtb"

    # Structural verification for both host and otg DTBs
    for variant_dtb in "$host_dtb" "$otg_dtb"; do
        local text
        text=$(dtc -I dtb -O dts "$variant_dtb" 2>/dev/null || true)
        grep -q -F -- "google,kodama-$sku" <<<"$text" || { echo "$variant_dtb missing google,kodama-$sku" >&2; exit 1; }
        grep -q -F -- "$expected_panel" <<<"$text" || { echo "$variant_dtb missing panel $expected_panel" >&2; exit 1; }
        grep -q -F -- "$expected_cam" <<<"$text" || { echo "$variant_dtb missing rear sensor $expected_cam" >&2; exit 1; }
        grep -q -F -- 'ovti,ov02a10' <<<"$text" || { echo "$variant_dtb missing front sensor ovti,ov02a10" >&2; exit 1; }
        grep -q -F -- 'mediatek,mt8183-seninf' <<<"$text" || { echo "$variant_dtb missing seninf" >&2; exit 1; }
        if grep -q -F -- 'ite,it6505' <<<"$text"; then
            echo "$variant_dtb still has ite,it6505 enabled" >&2
            exit 1
        fi
    done

    echo "OK $sku: panel=$expected_panel cam=$expected_cam -> $host_dtb, $otg_dtb"
}

build_one sku16  "auo,b101uan08.3"  "mt8183-kukui-kodama-ov5695.dtsi" "ovti,ov5695"
build_one sku32  "boe,tv101wum-n53" "mt8183-kukui-kodama-ov5695.dtsi" "ovti,ov5695"
build_one sku272 "auo,b101uan08.3"  "mt8183-kukui-kodama-gc5035.dtsi" "galaxycore,gc5035"
build_one sku288 "boe,tv101wum-n53" "mt8183-kukui-kodama-gc5035.dtsi" "galaxycore,gc5035"
