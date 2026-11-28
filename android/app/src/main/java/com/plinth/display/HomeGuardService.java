package com.plinth.display;

import android.accessibilityservice.AccessibilityService;
import android.app.ActivityManager;
import android.content.Context;
import android.content.Intent;
import android.util.Log;
import android.view.accessibility.AccessibilityEvent;

import java.util.List;

/**
 * Keeps Home on the dashboard.
 *
 * Fire OS protects its launcher, so it can give the launcher role to no one else and accepts no
 * adb switch. This service watches for the stock launcher taking the foreground and brings the
 * display straight back, which is the only route left on those tablets. It reads no window
 * content: the package name of a window-state change is enough.
 */
public class HomeGuardService extends AccessibilityService {
    private static final String STOCK_LAUNCHER = "com.amazon.firelauncher";

    @Override public void onAccessibilityEvent(AccessibilityEvent event) {
        if (event == null || event.getEventType() != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return;
        CharSequence from = event.getPackageName();
        if (from == null || !STOCK_LAUNCHER.contentEquals(from)) return;
        // Raising our own task survives the background-activity-start policy that drops a plain
        // startActivity() from here; fall back to one if the task has gone.
        if (raiseTask()) return;
        Intent back = new Intent(this, MainActivity.class);
        back.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            startActivity(back);
        } catch (Exception ignored) {
            // Nothing more to try: the display is simply left on the launcher.
        }
    }

    private boolean raiseTask() {
        try {
            ActivityManager am = (ActivityManager) getSystemService(Context.ACTIVITY_SERVICE);
            List<ActivityManager.AppTask> tasks = am.getAppTasks();
            if (tasks == null || tasks.isEmpty()) return false;
            tasks.get(0).moveToFront();
            return true;
        } catch (Exception e) {
            Log.w("HomeGuard", "could not raise the display task", e);
            return false;
        }
    }

    @Override public void onInterrupt() {}
}
