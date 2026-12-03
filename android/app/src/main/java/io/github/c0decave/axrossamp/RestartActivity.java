package io.github.c0decave.axrossamp;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;

import java.io.File;

/**
 * Starts the player afresh once its old process is gone (MainActivity
 * .onDestroy, a change no manifest can list while the app was shown). It
 * runs in a process of its own (":restart", see the manifest) and in a task
 * of its own, shows nothing (translucent, no history, not in recents), waits
 * until /proc/PID of the old process has gone - at most 5 s - and only then
 * starts MainActivity in a clean task: the start can no longer race the
 * system's relaunch inside the dying process. It finishes and ends its own
 * small process after.
 */
public final class RestartActivity extends Activity {
    static final String EXTRA_PID = "amp.restart.pid";
    private static final String TAG = "axrossamp";
    private static final long WAIT_MS = 5000;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        final int pid = getIntent().getIntExtra(EXTRA_PID, -1);
        final boolean resume = getIntent().getBooleanExtra(MainActivity.EXTRA_RESUME, false);
        Thread waiter = new Thread(() -> {
            long until = SystemClock.uptimeMillis() + WAIT_MS;
            while (pid > 0 && new File("/proc/" + pid).exists() && SystemClock.uptimeMillis() < until) {
                SystemClock.sleep(20);
            }
            boolean gone = pid <= 0 || !new File("/proc/" + pid).exists();
            runOnUiThread(() -> start(resume, gone));
        }, "amp-restart");
        waiter.setDaemon(true);
        waiter.start();
    }

    private void start(boolean resume, boolean gone) {
        Log.i(TAG, "restart: the old process " + (gone ? "is gone" : "is still there after 5 s")
                + "; the player starts afresh" + (resume ? " and plays on" : ""));
        Intent main = new Intent(this, MainActivity.class);
        main.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK
                | Intent.FLAG_ACTIVITY_NO_ANIMATION);
        main.putExtra(MainActivity.EXTRA_RESUME, resume);
        try {
            startActivity(main);
        } catch (RuntimeException e) {
            Log.w(TAG, "restart: MainActivity could not be started: " + e);
        }
        finish();
        overridePendingTransition(0, 0);
        // (this process has done its work)
        new Handler(Looper.getMainLooper()).postDelayed(
                () -> Process.killProcess(Process.myPid()), 1000);
    }
}
