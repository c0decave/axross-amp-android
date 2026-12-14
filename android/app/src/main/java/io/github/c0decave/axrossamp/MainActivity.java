package io.github.c0decave.axrossamp;

import android.app.ActivityManager;
import android.app.NativeActivity;
import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.os.Process;
import android.util.Log;

/**
 * The one activity: a NativeActivity whose window the Rust side draws into
 * (libaxrossamp.so, android_main). Everything Java has to do lives in
 * {@link Bridge}, so that the activity's base class can change (GameActivity,
 * step 2) without touching it.
 */
public final class MainActivity extends NativeActivity {
    static {
        // NativeActivity loads the library by itself, but outside the class
        // loader's list: without this the VM does not find Bridge's native
        // method in it.
        System.loadLibrary("axrossamp");
    }

    private Bridge bridge;

    /** The music to play on after a start (a restart, or "play on" tapped). */
    static final String EXTRA_RESUME = "amp.resume";
    /** "The music stopped by a system change - tap to play on". */
    private static final int PLAY_ON_NOTIFICATION = 2;
    /** At most this many restarts a minute (an overlay applied again and again). */
    private static final int RESTARTS_A_MINUTE = 3;

    /** Paused or stopped as part of being made anew: it was shown then. */
    private boolean shownAtChange;

    /** An activity of this process has started android_main already. */
    private static boolean started;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        // One android_main a process (winit makes one event loop a process):
        // a second activity in the same one - the system or a launcher
        // starting it again before the first one is destroyed (a new task
        // over the old, CLEAR_TASK) - would start a second android_main that
        // cannot draw. So this one is started afresh, in a new process, and
        // this process ends now, before any native code runs again.
        if (started) {
            Log.i("axrossamp", "a second activity in one process: started afresh in a new one");
            Intent again = new Intent(getIntent());
            again.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
            startActivity(again);
            Process.killProcess(Process.myPid());
            return;
        }
        started = true;
        // (before super.onCreate: that starts android_main, which may call
        // bridgeCall at once)
        bridge = new Bridge(this);
        bridge.edgeToEdge();
        super.onCreate(savedInstanceState);
        bridge.watchInsets();
        bridge.catchMediaKeys();
        bridge.reportLastExit();
        bridge.testTracks(getIntent());
        bridge.testFocus();
        cancelPlayOn();
        resumeIfAsked(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        bridge.testTracks(intent);
        cancelPlayOn();
        resumeIfAsked(intent);
    }

    /** Called from Rust (any thread): see Bridge.call. */
    @SuppressWarnings("unused")
    public int bridgeCall(int what, String arg) {
        Bridge b = bridge;
        return b == null ? -1 : b.call(what, arg);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        bridge.onActivityResult(requestCode, resultCode, data);
    }

    @Override
    protected void onStart() {
        super.onStart();
        bridge.startWatchdog();
        Bridge.event(Bridge.EVENT_LIFECYCLE, 1, 0, 0, 0, null);
    }

    @Override
    protected void onResume() {
        super.onResume();
        // (in front: a moment Android 12+ allows the playback service to
        // start in - music that plays without it gets it now)
        PlaybackService.shown(this);
    }

    @Override
    protected void onPause() {
        if (isChangingConfigurations()) {
            shownAtChange = true;
        }
        super.onPause();
    }

    @Override
    protected void onStop() {
        if (isChangingConfigurations()) {
            shownAtChange = true;
        }
        // (the music plays on: the playback service keeps the process; the
        // watchdog does not wake a hidden app)
        Bridge.event(Bridge.EVENT_LIFECYCLE, 0, 0, 0, 0, null);
        bridge.stopWatchdog();
        super.onStop();
    }

    /**
     * The activity is gone for good (the task swiped away, a configuration
     * change the manifest does not list, "Don't keep activities"): so is the
     * process. android_main cannot run twice in one process (winit makes one
     * event loop a process), and the NativeActivity glue would wait here for
     * an android_main that never returns (winit 0.30 ignores Destroy) - the
     * main thread blocked for good, an ANR. The next start is a fresh
     * process.
     *
     * Destroyed only to be made anew - a configuration change no manifest
     * can list: an overlay, which is what switching between gesture and
     * three-button navigation is, or the system colours a new wallpaper
     * brings on Android 12 and later. Android would create the activity
     * again in this process, which is ending. Before it ends, the player
     * saves where it is (EVENT_SAVE_NOW, waited for at most 200 ms). Then:
     *
     * - shown at the change (in front): started afresh by RestartActivity,
     *   in a process of its own, once this one is gone - not from here,
     *   where a start raced the system's own relaunch and was lost once;
     *   the music plays on if it played. At most three times a minute.
     * - in the background (music playing under another app): the app ends
     *   quietly - never popping up over what the user is doing - and, if
     *   music played, a notification offers to play on where it was.
     */
    @Override
    protected void onDestroy() {
        bridge.stopWatchdog();
        boolean changing = isChangingConfigurations();
        Playback playback = Playback.peek();
        boolean playing = playback != null && playback.state == Playback.PLAYING;
        // (the place in the track kept before the process ends - for any
        // end: made anew, the task removed from the recent apps, Back's
        // finish)
        Bridge.event(Bridge.EVENT_SAVE_NOW, 200, 0, 0, 0, null);
        bridge.release();
        if (changing) {
            boolean front = shownAtChange || inFront();
            if (front && restartAllowed()) {
                Log.i("axrossamp", "the activity is made anew (a change no manifest can list) while shown: "
                        + "started afresh in a new process" + (playing ? ", the music to play on" : ""));
                Intent restart = new Intent(this, RestartActivity.class);
                restart.putExtra(RestartActivity.EXTRA_PID, Process.myPid());
                restart.putExtra(EXTRA_RESUME, playing);
                restart.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION);
                try {
                    startActivity(restart);
                } catch (RuntimeException e) {
                    Log.w("axrossamp", "the restart could not be started: " + e);
                }
            } else if (front) {
                Log.i("axrossamp", "the activity is made anew too often (" + RESTARTS_A_MINUTE
                        + " times a minute): not started again");
            } else {
                Log.i("axrossamp", "the activity is made anew in the background: the app ends quietly, its state kept"
                        + (playing ? "; a notification offers to play on" : ""));
                if (playing) {
                    offerToPlayOn();
                }
            }
        }
        Log.i("axrossamp", "the activity is destroyed: the process ends");
        Process.killProcess(Process.myPid());
        super.onDestroy();
    }

    /** The process is the one the user looks at (its activity on top). */
    private static boolean inFront() {
        ActivityManager.RunningAppProcessInfo info = new ActivityManager.RunningAppProcessInfo();
        ActivityManager.getMyMemoryState(info);
        return info.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND;
    }

    /** Fewer than RESTARTS_A_MINUTE restarts in the last minute (counted here). */
    private boolean restartAllowed() {
        SharedPreferences prefs = getSharedPreferences("restart", MODE_PRIVATE);
        long now = System.currentTimeMillis();
        StringBuilder kept = new StringBuilder();
        int recent = 0;
        for (String time : prefs.getString("times", "").split(",")) {
            try {
                long at = Long.parseLong(time);
                if (at <= now && now - at < 60_000) {
                    recent++;
                    kept.append(at).append(',');
                }
            } catch (NumberFormatException e) {
                // (an empty or broken entry: dropped)
            }
        }
        if (recent >= RESTARTS_A_MINUTE) {
            return false;
        }
        kept.append(now);
        // (commit, not apply: the process ends right after)
        prefs.edit().putString("times", kept.toString()).commit();
        return true;
    }

    /** "The music stopped by a system change - tap to play on" (the process ends). */
    private void offerToPlayOn() {
        try {
            Intent open = new Intent(this, MainActivity.class)
                    .putExtra(EXTRA_RESUME, true)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            PendingIntent tap = PendingIntent.getActivity(this, 0, open,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
            Notification notification = new Notification.Builder(this, Playback.CHANNEL)
                    .setSmallIcon(R.drawable.ic_launcher_monochrome)
                    .setContentTitle("Music stopped by a system change")
                    .setContentText("Tap to play on where it was.")
                    .setContentIntent(tap)
                    .setAutoCancel(true)
                    .build();
            getSystemService(NotificationManager.class).notify(PLAY_ON_NOTIFICATION, notification);
        } catch (RuntimeException e) {
            Log.w("axrossamp", "no play-on notification: " + e);
        }
    }

    private void cancelPlayOn() {
        try {
            getSystemService(NotificationManager.class).cancel(PLAY_ON_NOTIFICATION);
        } catch (RuntimeException e) {
            Log.w("axrossamp", "cancel play-on: " + e);
        }
    }

    /** Started with EXTRA_RESUME: the restored track plays (queued until the player is up). */
    private void resumeIfAsked(Intent intent) {
        if (intent != null && intent.getBooleanExtra(EXTRA_RESUME, false)) {
            intent.removeExtra(EXTRA_RESUME);
            Log.i("axrossamp", "started to play on: the restored track plays");
            Bridge.event(Bridge.EVENT_MEDIA, Bridge.MEDIA_PLAY, 0, 0, 0, null);
        }
    }
}
