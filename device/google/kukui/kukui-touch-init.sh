#!/system/bin/sh
# Restore a user-selected internal touch orientation before InputReader starts.
CONF=/data/system/kukui_touch_orientation
[ -f "$CONF" ] || exit 0
restorecon "$CONF" 2>/dev/null || true
val=$(tr -d ' \t\r\n' < "$CONF")
case "$val" in
    ORIENTATION_0|ORIENTATION_90|ORIENTATION_180|ORIENTATION_270)
        setprop persist.sys.kukui.touch.orientation "$val"
        ;;
    auto|'')
        setprop persist.sys.kukui.touch.orientation ""
        ;;
esac
