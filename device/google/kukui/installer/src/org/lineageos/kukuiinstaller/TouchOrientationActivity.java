package org.lineageos.kukuiinstaller;

import android.content.SharedPreferences;
import android.graphics.Insets;
import android.hardware.input.InputManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemProperties;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.TextView;

import androidx.appcompat.app.AlertDialog;
import androidx.appcompat.app.AppCompatActivity;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.color.DynamicColors;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.io.File;
import java.io.FileWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * Optional USB-boot window to pick and live-test the touchscreen orientation
 * before flashing eMMC, with a 15-second auto-revert safety countdown.
 */
public class TouchOrientationActivity extends AppCompatActivity {
    static final String EXTRA_AUTO_PROMPT = "auto_prompt";
    private static final String PROP_ORIENTATION = "persist.sys.kukui.touch.orientation";
    private static final String REFRESH_PORT = "__kukui_touch_refresh__";
    private static final int REVERT_SECONDS = 15;
    private static final String[] OPTIONS = {
            "auto",
            "ORIENTATION_0",
            "ORIENTATION_90",
            "ORIENTATION_180",
            "ORIENTATION_270"
    };

    private final Handler handler = new Handler(Looper.getMainLooper());
    private TextView statusView;
    private MaterialButton[] optionButtons;
    private String currentOrientation = "auto";
    private String rollbackOrientation = "auto";
    private String pendingOrientation = "";
    private String pendingReqId = "";
    private boolean awaitingConfirm;
    private int requestSeq;
    private AlertDialog confirmDialog;
    private int remainingSeconds;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        DynamicColors.applyToActivityIfAvailable(this);
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        setContentView(R.layout.activity_touch_orientation);

        View scroll = findViewById(R.id.touch_scroll);
        scroll.setOnApplyWindowInsetsListener((v, insets) -> {
            int types = WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout()
                    | WindowInsets.Type.captionBar();
            Insets bars = insets.getInsets(types);
            int top = Math.max(bars.top, dp(32));
            v.setPadding(bars.left, top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });

        statusView = findViewById(R.id.touch_status);
        optionButtons = new MaterialButton[]{
                findViewById(R.id.btn_auto),
                findViewById(R.id.btn_0),
                findViewById(R.id.btn_90),
                findViewById(R.id.btn_180),
                findViewById(R.id.btn_270)
        };
        for (int i = 0; i < OPTIONS.length; i++) {
            final String opt = OPTIONS[i];
            optionButtons[i].setOnClickListener(v -> applyCandidate(opt, true));
        }

        MaterialButton skipBtn = findViewById(R.id.btn_skip);
        skipBtn.setOnClickListener(v -> {
            markPromptDone();
            finish();
        });

        currentOrientation = readPropOrientation();
        updateStatusLabel(getString(R.string.touch_current, labelFor(currentOrientation)));
        highlightCurrentButton();
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        dismissConfirmDialog();
        super.onDestroy();
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (confirmDialog != null && confirmDialog.isShowing()) {
                revertOrientation();
                return true;
            }
            String next = nextOption(currentOrientation);
            applyCandidate(next, true);
            return true;
        }
        if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
            if (confirmDialog != null && confirmDialog.isShowing()) {
                keepOrientation();
                return true;
            }
            markPromptDone();
            finish();
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    private void applyCandidate(String target, boolean askConfirm) {
        if (!pendingReqId.isEmpty()) {
            return;
        }
        if (askConfirm && target.equals(currentOrientation)) {
            return;
        }
        if (askConfirm) {
            rollbackOrientation = currentOrientation;
        }
        pendingOrientation = target;
        awaitingConfirm = askConfirm;
        pendingReqId = String.valueOf(++requestSeq);
        updateStatusLabel(getString(R.string.touch_applying, labelFor(target)));

        File dir = filesDir();
        if (!dir.isDirectory() && !dir.mkdirs()) {
            pendingReqId = "";
            return;
        }
        File status = new File(dir, "status");
        if (status.exists()) {
            // Avoid matching a previous status before kukui_installd writes the new one.
            //noinspection ResultOfMethodCallIgnored
            status.delete();
        }
        File req = new File(dir, "request");
        try (FileWriter writer = new FileWriter(req)) {
            writer.write("op=set_touch\norientation=" + target + "\nreq_id=" + pendingReqId + "\n");
        } catch (IOException e) {
            pendingReqId = "";
            updateStatusLabel(String.valueOf(e.getMessage()));
            return;
        }
        handler.postDelayed(pollTouchApply, 100);
    }

    private final Runnable pollTouchApply = new Runnable() {
        @Override
        public void run() {
            if (pendingReqId.isEmpty()) {
                return;
            }
            File status = new File(filesDir(), "status");
            if (status.isFile()) {
                String text = readText(status.getPath());
                String state = value(text, "state");
                String reqId = value(text, "req_id");
                if ("touch_done".equals(state) && pendingReqId.equals(reqId)) {
                    pendingReqId = "";
                    currentOrientation = pendingOrientation;
                    refreshInputReader();
                    highlightCurrentButton();
                    if (awaitingConfirm) {
                        showConfirmCountdown();
                    } else {
                        updateStatusLabel(getString(R.string.touch_reverted,
                                labelFor(currentOrientation)));
                    }
                    return;
                } else if ("failed".equals(state)) {
                    pendingReqId = "";
                    updateStatusLabel(value(text, "code"));
                    return;
                }
            }
            handler.postDelayed(this, 100);
        }
    };

    private void refreshInputReader() {
        InputManager im = getSystemService(InputManager.class);
        if (im == null) {
            return;
        }
        try {
            im.addPortAssociation(REFRESH_PORT, 0);
            im.removePortAssociation(REFRESH_PORT);
        } catch (SecurityException | IllegalArgumentException ignored) {
        }
    }

    private void showConfirmCountdown() {
        dismissConfirmDialog();
        remainingSeconds = REVERT_SECONDS;
        confirmDialog = new MaterialAlertDialogBuilder(this)
                .setTitle(R.string.touch_confirm_title)
                .setMessage(getString(R.string.touch_confirm_message,
                        labelFor(currentOrientation), remainingSeconds))
                .setCancelable(false)
                .setPositiveButton(R.string.touch_confirm_keep, (d, w) -> keepOrientation())
                .setNegativeButton(R.string.touch_confirm_revert, (d, w) -> revertOrientation())
                .create();
        confirmDialog.show();
        handler.postDelayed(countdownTick, 1000);
    }

    private final Runnable countdownTick = new Runnable() {
        @Override
        public void run() {
            if (confirmDialog == null || !confirmDialog.isShowing()) {
                return;
            }
            remainingSeconds--;
            if (remainingSeconds <= 0) {
                revertOrientation();
                return;
            }
            confirmDialog.setMessage(getString(R.string.touch_confirm_message,
                    labelFor(currentOrientation), remainingSeconds));
            handler.postDelayed(this, 1000);
        }
    };

    private void keepOrientation() {
        handler.removeCallbacks(countdownTick);
        dismissConfirmDialog();
        markPromptDone();
        updateStatusLabel(getString(R.string.touch_kept, labelFor(currentOrientation)));
    }

    private void revertOrientation() {
        handler.removeCallbacks(countdownTick);
        dismissConfirmDialog();
        applyCandidate(rollbackOrientation, false);
    }

    private void dismissConfirmDialog() {
        if (confirmDialog != null && confirmDialog.isShowing()) {
            confirmDialog.dismiss();
        }
        confirmDialog = null;
    }

    private void markPromptDone() {
        SharedPreferences prefs = getSharedPreferences(
                TouchBootReceiver.PREFS_NAME, MODE_PRIVATE);
        prefs.edit().putBoolean(TouchBootReceiver.KEY_PROMPT_DONE, true).apply();
    }

    private void highlightCurrentButton() {
        for (int i = 0; i < OPTIONS.length; i++) {
            boolean selected = OPTIONS[i].equals(currentOrientation);
            optionButtons[i].setStrokeWidth(selected ? dp(3) : dp(1));
        }
    }

    private void updateStatusLabel(String text) {
        statusView.setText(text);
    }

    private String readPropOrientation() {
        String val = SystemProperties.get(PROP_ORIENTATION, "").trim();
        for (String opt : OPTIONS) {
            if (opt.equals(val)) {
                return opt;
            }
        }
        return "auto";
    }

    private String nextOption(String cur) {
        for (int i = 0; i < OPTIONS.length; i++) {
            if (OPTIONS[i].equals(cur)) {
                return OPTIONS[(i + 1) % OPTIONS.length];
            }
        }
        return OPTIONS[0];
    }

    private String labelFor(String opt) {
        return switch (opt) {
            case "ORIENTATION_0" -> getString(R.string.touch_opt_0);
            case "ORIENTATION_90" -> getString(R.string.touch_opt_90);
            case "ORIENTATION_180" -> getString(R.string.touch_opt_180);
            case "ORIENTATION_270" -> getString(R.string.touch_opt_270);
            default -> getString(R.string.touch_opt_auto);
        };
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private File filesDir() {
        File dir = getExternalFilesDir(null);
        return dir != null ? dir : getFilesDir();
    }

    private static String value(String text, String key) {
        for (String line : text.split("\n")) {
            if (line.startsWith(key + "=")) {
                return line.substring(key.length() + 1);
            }
        }
        return "";
    }

    private static String readText(String path) {
        try {
            return Files.readString(new File(path).toPath(), StandardCharsets.UTF_8);
        } catch (IOException e) {
            return "";
        }
    }
}
