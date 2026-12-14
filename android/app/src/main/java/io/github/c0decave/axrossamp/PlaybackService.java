package io.github.c0decave.axrossamp;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.util.Log;

/**
 * The playback service: while music plays, a foreground service of the
 * type mediaPlayback with the media notification ({@link Playback}), so
 * that Android keeps the process - and the player's thread, the engine and
 * its sound - with the app hidden, the screen off, on the lock screen.
 *
 * It follows the player's state ({@link #follow}, the decisions in
 * {@link ServicePlan}): playing - started (from the user's play, or from
 * the media session's or notification's command: the cases Android 12+
 * lets an app start a foreground service in) and in the foreground; paused
 * - out of the foreground, its notification stays and can be swiped away
 * (which ends the service) - but paused for a moment only, while a call
 * or an alarm has the sound, it stays in the foreground for up to
 * {@link ServicePlan#HOLD_MS}, or Android 12+ would not let the music
 * play on after it; stopped or nothing to play - ended after
 * {@link ServicePlan#END_DELAY_MS}, so that a new list handed over right
 * at the end of the old one plays on in the same service. A start or a
 * return to the foreground Android refuses pauses the music and says why
 * (the notification, the app's note): never music that plays on until the
 * process is frozen. The player itself lives in the process, not in this
 * service: the service is what keeps the process.
 *
 * Android 9 needs FOREGROUND_SERVICE; 10+ the type in the manifest; 14+
 * FOREGROUND_SERVICE_MEDIA_PLAYBACK and the type at startForeground.
 */
public final class PlaybackService extends Service {
    private static final String TAG = "axrossamp";

    /** The decisions (main thread only). */
    private static final ServicePlan plan = new ServicePlan();
    private static final Handler main = new Handler(Looper.getMainLooper());

    /**
     * The running service, not asked to end (main thread only): from its
     * onStartCommand on - before that it has not been in the foreground,
     * and ending it then would crash the app ("did not then call
     * startForeground"); its onStartCommand does what is due.
     */
    private static PlaybackService running;

    /** This one was asked to end: its onDestroy is no news to the plan. */
    private boolean ending;

    /** On the main thread: the service as the player's state wants it. */
    static void follow(Context context, int state, boolean hold) {
        switch (plan.follow(state, hold)) {
            case START:
                start(context);
                break;
            case FOREGROUND:
                // (none yet: on its way - its onStartCommand shows it)
                if (running != null) {
                    running.show(Playback.PLAYING);
                }
                break;
            case BACKGROUND:
                if (running != null) {
                    running.show(Playback.PAUSED);
                }
                break;
            case HOLD: {
                Log.i(TAG, "paused for a moment (another app has the sound): the playback service stays"
                        + " in the foreground, at most " + ServicePlan.HOLD_MS / 60_000 + " min");
                int token = plan.holdToken();
                main.postDelayed(() -> holdIfDue(token), ServicePlan.HOLD_MS);
                // (none yet: on its way - its onStartCommand finds the hold)
                if (running != null) {
                    running.refresh();
                }
                break;
            }
            case END_LATER: {
                Log.i(TAG, "the music stopped: the playback service stays "
                        + ServicePlan.END_DELAY_MS / 1000 + " s, then goes unless it plays again");
                int token = plan.endToken();
                main.postDelayed(() -> endIfDue(token), ServicePlan.END_DELAY_MS);
                // (still in the foreground till then: what it shows is the
                // state now)
                if (running != null) {
                    running.refresh();
                }
                break;
            }
            case NOTHING:
            default: {
                // (no service: the notification of a refused start, if it
                // is up, follows the state)
                Playback playback = Playback.peek();
                if (playback != null && running == null) {
                    playback.followAlone(state);
                } else if (running != null) {
                    running.refresh();
                }
                break;
            }
        }
    }

    /** The activity is shown: if the music plays without the service, started now (Android allows it). */
    static void shown(Context context) {
        Playback playback = Playback.peek();
        if (playback != null && plan.shown(playback.state)) {
            Log.i(TAG, "the app is shown, the music plays without the playback service: started now");
            start(context);
        }
    }

    private static void start(Context context) {
        plan.starting();
        Intent intent = new Intent(context, PlaybackService.class);
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(intent);
            } else {
                context.startService(intent);
            }
        } catch (RuntimeException e) {
            // (Android 12+ refuses a start from the background outside the
            // allowed cases: ForegroundServiceStartNotAllowedException)
            refused(false, "the playback service could not start: " + e);
        }
    }

    /**
     * Android refused the service its foreground: without it the process
     * is frozen or killed sooner or later, the music with it, while the
     * lock screen still says it plays. So the music is paused - where it
     * is kept - and the user told why: in the notification, whose play
     * button (or a headset's, or the app) is a start Android allows.
     */
    private static void refused(boolean serviceLives, String why) {
        Log.w(TAG, why);
        plan.startRefused(serviceLives);
        Playback playback = Playback.peek();
        if (playback == null) {
            return;
        }
        Log.w(TAG, "the music paused: Android did not let it play on in the background");
        playback.refused(Playback.REFUSED);
        // (the player pauses, its status says why: src/service.rs)
        Playback.send(Bridge.MEDIA_PAUSE_REFUSED, 0);
    }

    /** A moment that became long: out of the foreground, as any pause. */
    private static void holdIfDue(int token) {
        if (!plan.holdDue(token)) {
            return;
        }
        Log.i(TAG, "paused for " + ServicePlan.HOLD_MS / 60_000
                + " min: the playback service leaves the foreground");
        if (running != null) {
            running.show(Playback.PAUSED);
        }
    }

    private static void endIfDue(int token) {
        if (!plan.endDue(token)) {
            return;
        }
        // (none yet: its onStartCommand finds it not wanted, and ends it)
        if (running != null) {
            running.end();
        }
    }

    /** The notification was swiped away (it can be while paused). */
    static void dismissed(Context context) {
        Playback playback = Playback.peek();
        int state = playback == null ? Playback.NONE : playback.state;
        if (playback != null) {
            playback.dismissedAlone();
        }
        if (plan.dismissed(state) && running != null) {
            running.end();
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        Log.i(TAG, "the playback service is there");
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        Playback playback = Playback.peek();
        // (started with startForegroundService: in the foreground at once,
        // whatever the state is by now - an Android 8+ rule - then as the
        // state wants it)
        int state = playback == null ? Playback.NONE : playback.state;
        boolean wanted = !ending && playback != null && plan.wanted();
        if (wanted) {
            running = this;
        }
        if (wanted && state == Playback.PLAYING) {
            show(state);
        } else {
            try {
                foreground(notification());
            } catch (RuntimeException e) {
                // (not playing: nothing to pause, nothing to tell)
                Log.w(TAG, "the playback service could not come to the foreground: " + e);
            }
        }
        if (!wanted) {
            // (asked to end before it was there, or no player at all)
            end();
        } else if (state == Playback.PAUSED && plan.holding()) {
            // (paused for a moment: it stays in the foreground, as started)
            refresh();
        } else if (state == Playback.PAUSED) {
            show(state);
        } else if (state != Playback.PLAYING) {
            // (stopped: its end waits - ServicePlan's END_LATER)
            refresh();
        }
        // (if the process is gone, the service is not to come back alone:
        // the player that played is gone with it)
        return START_NOT_STICKY;
    }

    private Notification notification() {
        Playback playback = Playback.peek();
        return playback != null
                ? playback.notification()
                : new Notification.Builder(this, Playback.CHANNEL)
                        .setSmallIcon(R.drawable.ic_launcher_monochrome)
                        .setContentTitle("axross-amp")
                        .build();
    }

    private void show(int state) {
        if (state == Playback.PLAYING) {
            Playback playback = Playback.peek();
            if (playback != null) {
                // (a refusal made good: the notification as usual again)
                playback.refused(null);
            }
            try {
                foreground(notification());
                plan.started();
            } catch (RuntimeException e) {
                // (back to the foreground from the background, refused on
                // Android 12+ outside the allowed cases)
                // (the notification, with why, comes from Playback.refused)
                refused(true, "the playback service could not come to the foreground: " + e);
            }
        } else {
            // (paused: out of the foreground, the notification stays and
            // may be swiped away)
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(STOP_FOREGROUND_DETACH);
            } else {
                stopForeground(false);
            }
            notifyPlain(notification());
        }
    }

    private void foreground(Notification notification) {
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(Playback.NOTIFICATION, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        } else {
            startForeground(Playback.NOTIFICATION, notification);
        }
    }

    /** The notification anew, the service as it is (in the foreground or not). */
    private void refresh() {
        notifyPlain(notification());
    }

    private void notifyPlain(Notification notification) {
        NotificationManager manager = getSystemService(NotificationManager.class);
        if (manager != null) {
            try {
                manager.notify(Playback.NOTIFICATION, notification);
            } catch (RuntimeException e) {
                // (Android 13+ without the notification permission)
                Log.w(TAG, "no notification: " + e);
            }
        }
    }

    private void end() {
        // (gone for the plan and for follow at once: what plays from now on
        // starts a new service, never this one that is about to be
        // destroyed)
        ending = true;
        if (running == this) {
            running = null;
        }
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE);
        } else {
            stopForeground(true);
        }
        NotificationManager manager = getSystemService(NotificationManager.class);
        if (manager != null) {
            manager.cancel(Playback.NOTIFICATION);
        }
        stopSelf();
    }

    @Override
    public void onDestroy() {
        if (running == this) {
            running = null;
        }
        if (!ending) {
            // (not asked to: the system's doing - playing on, the next
            // state starts it anew where Android allows)
            plan.destroyed();
        }
        Log.i(TAG, "the playback service ends");
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
