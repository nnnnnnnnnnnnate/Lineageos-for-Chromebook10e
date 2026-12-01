package org.lineageos.kukuiinstaller;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.SystemProperties;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * On USB boot only, offers a one-time optional touchscreen orientation selector
 * before the user flashes eMMC.
 */
public class TouchBootReceiver extends BroadcastReceiver {
    static final String PREFS_NAME = "kukui_touch_prefs";
    static final String KEY_PROMPT_DONE = "usb_prompt_done";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            return;
        }
        if (!isUsbBoot()) {
            return;
        }
        SharedPreferences prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
        if (prefs.getBoolean(KEY_PROMPT_DONE, false)) {
            return;
        }
        Intent activity = new Intent(context, TouchOrientationActivity.class);
        activity.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        activity.putExtra(TouchOrientationActivity.EXTRA_AUTO_PROMPT, true);
        context.startActivity(activity);
    }

    static boolean isUsbBoot() {
        String bootDevices = SystemProperties.get("ro.boot.boot_devices", "");
        if (bootDevices.contains("11201000.usb") || bootDevices.contains("11200000.usb")) {
            return true;
        }
        if (!bootDevices.isEmpty()) {
            return false;
        }
        String superDev = readLink("/dev/block/by-name/super");
        if (superDev.isEmpty()) {
            return false;
        }
        String node = new File(superDev).getName();
        if (node.startsWith("dm-")) {
            File[] kids = new File("/sys/class/block/" + node + "/slaves").listFiles();
            if (kids != null && kids.length > 0) {
                node = kids[0].getName();
            }
        }
        while (new File("/sys/class/block/" + node + "/partition").exists()) {
            String link = readLink("/sys/class/block/" + node);
            int slash = link.lastIndexOf('/');
            if (slash <= 0) {
                break;
            }
            String parent = link.substring(0, slash);
            int slash2 = parent.lastIndexOf('/');
            String disk = slash2 >= 0 ? parent.substring(slash2 + 1) : parent;
            if (disk.isEmpty() || disk.equals(node)) {
                break;
            }
            node = disk;
        }
        String diskPath = readLink("/sys/class/block/" + node);
        return diskPath.contains("11201000.usb") || diskPath.contains("11200000.usb");
    }

    private static String readLink(String path) {
        try {
            return Files.readSymbolicLink(Path.of(path)).toString();
        } catch (Exception e) {
            return "";
        }
    }
}
