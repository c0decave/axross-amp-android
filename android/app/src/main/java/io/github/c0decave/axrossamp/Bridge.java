package io.github.c0decave.axrossamp;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.database.Cursor;
import android.graphics.Insets;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.CancellationSignal;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.util.Log;
import android.view.DisplayCutout;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowManager;

import java.util.ArrayDeque;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * What the Rust side cannot do through the NDK: the Storage Access
 * Framework's pickers, reading content:// documents, the window's insets,
 * audio focus. One way in ({@link #call}) and one way out ({@link #event}),
 * each a single JNI signature; the numbers are the same as in
 * src/platform/mod.rs.
 *
 * Step 2 adds here: the playback service's start and stop, and a
 * MediaSession whose callbacks arrive as EVENT_MEDIA.
 */
final class Bridge {
    private static final String TAG = "axrossamp";

    // Rust -> Java (call)
    static final int CALL_PICK_FOLDER = 1;
    static final int CALL_PICK_FILES = 2;
    static final int CALL_OPEN_FD = 3;
    static final int CALL_REQUEST_FOCUS = 4;
    static final int CALL_ABANDON_FOCUS = 5;
    static final int CALL_LEAVE = 6;
    static final int CALL_SCREEN_ON = 7;
    static final int CALL_PLAYBACK = 8;
    static final int CALL_OPEN_URL = 9;

    // Java -> Rust (event)
    static final int EVENT_INSETS = 1;
    static final int EVENT_PICKED = 2;
    static final int EVENT_LIFECYCLE = 3;
    static final int EVENT_AUDIO_FOCUS = 4;
    static final int EVENT_NOISY = 5;
    /** A media command (the session's, the notification's): a = MEDIA_*, b = its argument. */
    static final int EVENT_MEDIA = 6;
    /** The main thread has been blocked a = that many ms (the watchdog). */
    static final int EVENT_STALL = 7;
    /** A line to show (text): how the app ended last time, if it crashed. */
    static final int EVENT_NOTE = 8;
    /** The process is about to end: the player saves now (a: wait at most, ms). */
    static final int EVENT_SAVE_NOW = 9;

    // the media commands (src/platform/mod.rs, MEDIA_*)
    static final int MEDIA_PLAY = 1;
    static final int MEDIA_PAUSE = 2;
    static final int MEDIA_TOGGLE = 3;
    static final int MEDIA_NEXT = 4;
    static final int MEDIA_PREVIOUS = 5;
    static final int MEDIA_STOP = 6;
    static final int MEDIA_FORWARD = 7;
    static final int MEDIA_REWIND = 8;
    static final int MEDIA_SEEK_TO = 9;
    /** Not the user's: Android refused the playback service - paused, the status says why. */
    static final int MEDIA_PAUSE_REFUSED = 10;

    private static final int REQUEST_FOLDER = 4201;
    private static final int REQUEST_FILES = 4202;

    /** A folder's tracks: no more than this many, no deeper than this. */
    private static final int MAX_TRACKS = 5000;
    private static final int MAX_DEPTH = 12;

    /**
     * A folder's tracks go to the Rust side in batches while it is read, so
     * that the first plays at once: the first batch at this many tracks (or
     * sooner, see BATCH_MS), the others at BATCH_MORE.
     */
    private static final int BATCH_FIRST = 25;
    private static final int BATCH_MORE = 250;
    private static final long BATCH_MS = 300;
    /** A folder whose listing takes longer than this is logged. */
    private static final long SLOW_QUERY_MS = 1000;
    /** The main thread blocked longer than this is logged (the watchdog). */
    private static final long STALL_MS = 2000;
    /**
     * A provider that has not handed a document over by then is asked to
     * stop (the Rust side gives up at 12 s; this ends the binder call
     * where the provider honours it, so the waiting thread goes too).
     */
    private static final long OPEN_CANCEL_MS = 11000;

    /** Counts the picks: a newer one ends the reading of an older one. */
    private final AtomicInteger picks = new AtomicInteger();
    private final boolean debuggable;

    private static native void nativeEvent(int kind, int a, int b, int c, int d, String text);

    /** An event for the Rust side; never throws (a missing library is logged). */
    static void event(int kind, int a, int b, int c, int d, String text) {
        try {
            nativeEvent(kind, a, b, c, d, text);
        } catch (UnsatisfiedLinkError e) {
            Log.e(TAG, "native event " + kind + " not delivered", e);
        }
    }

    private final Activity activity;
    private AudioFocusRequest focusRequest;
    private boolean noisyRegistered;

    private final AudioManager.OnAudioFocusChangeListener focusListener =
            change -> event(EVENT_AUDIO_FOCUS, change, 0, 0, 0, null);

    private final BroadcastReceiver noisyReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(intent.getAction())) {
                event(EVENT_NOISY, 0, 0, 0, 0, null);
            }
        }
    };

    Bridge(Activity activity) {
        this.activity = activity;
        this.debuggable = (activity.getApplicationInfo().flags
                & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0;
    }

    /** A file's name for the log: only a debug build logs names. */
    private String logName(String name) {
        if (debuggable) {
            return name;
        }
        int dot = name == null ? -1 : name.lastIndexOf('.');
        return dot < 0 ? "a file" : "a " + name.substring(dot) + " file";
    }

    /**
     * Debug builds only: files handed over by the emulator's test (`am start
     * ... --esa amp.paths /sdcard/...,...`) are played as if picked - no
     * picker can be driven there. A release ignores the extra.
     */
    void testTracks(Intent intent) {
        if (!debuggable || intent == null) {
            return;
        }
        String[] paths = intent.getStringArrayExtra("amp.paths");
        if (paths == null || paths.length == 0) {
            return;
        }
        StringBuilder out = new StringBuilder();
        for (String path : paths) {
            int slash = path.lastIndexOf('/');
            line(out, path, "", slash < 0 ? path : path.substring(slash + 1), -1);
        }
        Log.i(TAG, "test tracks: " + paths.length);
        event(EVENT_PICKED, paths.length, 0, picks.incrementAndGet(), paths.length, out.toString());
    }

    /** The debug build's test broadcast: a change of the audio focus, told. */
    static final String TEST_FOCUS = "io.github.c0decave.axrossamp.debug.TEST_FOCUS";

    /**
     * Debug builds only: the emulator's test tells the player a change of
     * the audio focus (`am broadcast -a ...TEST_FOCUS --ei change -2`, then
     * 1) with the app in the background - what a call does, which no test
     * can make there for certain. What Android then does to the playback
     * service is the real thing. Only the shell may send it (DUMP); a
     * release registers nothing.
     */
    void testFocus() {
        if (!debuggable) {
            return;
        }
        BroadcastReceiver receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                int change = intent.getIntExtra("change", 0);
                if (change == AudioManager.AUDIOFOCUS_GAIN || change == AudioManager.AUDIOFOCUS_LOSS
                        || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) {
                    Log.i(TAG, "test focus: " + change);
                    event(EVENT_AUDIO_FOCUS, change, 0, 0, 0, null);
                }
            }
        };
        Context app = activity.getApplicationContext();
        IntentFilter filter = new IntentFilter(TEST_FOCUS);
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                app.registerReceiver(receiver, filter, android.Manifest.permission.DUMP, null,
                        Context.RECEIVER_EXPORTED);
            } else {
                app.registerReceiver(receiver, filter, android.Manifest.permission.DUMP, null);
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "no test focus receiver: " + e);
        }
    }

    // -- the watchdog -------------------------------------------------------------------------

    private volatile long beat = SystemClock.uptimeMillis();
    /** Counts the watchdog's starts and stops: a thread runs while it is its own. */
    private final AtomicInteger watchdog = new AtomicInteger();

    /**
     * Twice a second the main thread is asked to beat; when it has not for
     * STALL_MS, what it and the app's threads are doing goes to the log -
     * Java's stacks here, the Rust side's steps through EVENT_STALL - once
     * a stall, and its end when it ends.
     */
    void startWatchdog() {
        int mine = watchdog.incrementAndGet();
        beat = SystemClock.uptimeMillis();
        Handler main = new Handler(Looper.getMainLooper());
        Thread dog = new Thread(() -> {
            boolean told = false;
            while (watchdog.get() == mine) {
                main.post(() -> beat = SystemClock.uptimeMillis());
                try {
                    Thread.sleep(500);
                } catch (InterruptedException e) {
                    return;
                }
                long blocked = SystemClock.uptimeMillis() - beat;
                if (blocked > STALL_MS && !told) {
                    told = true;
                    logStall(blocked);
                } else if (blocked <= 600 && told) {
                    told = false;
                    Log.w(TAG, "the main thread goes on again");
                }
            }
        }, "amp-watchdog");
        dog.setDaemon(true);
        dog.start();
    }

    /** Stopped while the activity is hidden: nothing wakes a hidden app. */
    void stopWatchdog() {
        watchdog.incrementAndGet();
    }

    private void logStall(long blocked) {
        Log.w(TAG, "the main thread has been blocked for " + blocked + " ms; its stack:");
        Thread main = Looper.getMainLooper().getThread();
        logStack(main, main.getStackTrace());
        for (Map.Entry<Thread, StackTraceElement[]> entry : Thread.getAllStackTraces().entrySet()) {
            Thread thread = entry.getKey();
            if (thread != main && thread.getName().startsWith("amp")) {
                logStack(thread, entry.getValue());
            }
        }
        event(EVENT_STALL, (int) Math.min(blocked, Integer.MAX_VALUE), 0, 0, 0, null);
    }

    private static void logStack(Thread thread, StackTraceElement[] stack) {
        StringBuilder text = new StringBuilder();
        text.append(thread.getName()).append(" (").append(thread.getState()).append(')');
        for (int i = 0; i < stack.length && i < 24; i++) {
            text.append("\n    at ").append(stack[i]);
        }
        Log.w(TAG, text.toString());
    }

    // -- the window ---------------------------------------------------------------------------

    /** The picture reaches under the system bars and around a cutout. */
    void edgeToEdge() {
        Window window = activity.getWindow();
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
        }
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams attributes = window.getAttributes();
            attributes.layoutInDisplayCutoutMode = Build.VERSION.SDK_INT >= 30
                    ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                    : WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(attributes);
        }
    }

    /**
     * The safe insets (system bars and cutout, in pixels) to the Rust side,
     * whenever they change: the native surface is the whole window.
     */
    @SuppressWarnings("deprecation")
    void watchInsets() {
        View decor = activity.getWindow().getDecorView();
        decor.setOnApplyWindowInsetsListener((view, insets) -> {
            int left;
            int top;
            int right;
            int bottom;
            if (Build.VERSION.SDK_INT >= 30) {
                Insets i = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                left = i.left;
                top = i.top;
                right = i.right;
                bottom = i.bottom;
            } else {
                left = insets.getSystemWindowInsetLeft();
                top = insets.getSystemWindowInsetTop();
                right = insets.getSystemWindowInsetRight();
                bottom = insets.getSystemWindowInsetBottom();
                if (Build.VERSION.SDK_INT >= 28) {
                    DisplayCutout cutout = insets.getDisplayCutout();
                    if (cutout != null) {
                        left = Math.max(left, cutout.getSafeInsetLeft());
                        top = Math.max(top, cutout.getSafeInsetTop());
                        right = Math.max(right, cutout.getSafeInsetRight());
                        bottom = Math.max(bottom, cutout.getSafeInsetBottom());
                    }
                }
            }
            event(EVENT_INSETS, left, top, right, bottom, null);
            return view.onApplyWindowInsets(insets);
        });
        decor.requestApplyInsets();
    }

    /**
     * Media keys with the app on screen. winit marks every key but the
     * volume ones as handled, so a headset's or keyboard's media keys would
     * stop at the window and never reach the media session (which is where
     * they go with the app in the background). A focused, empty view takes
     * them before the IME and the native side do, and hands them to the
     * app's own session: the same commands either way.
     */
    void catchMediaKeys() {
        View catcher = new View(activity) {
            @Override
            public boolean onKeyPreIme(int keyCode, android.view.KeyEvent event) {
                if (!isMediaKey(keyCode)) {
                    return super.onKeyPreIme(keyCode, event);
                }
                Playback playback = Playback.peek();
                if (playback != null) {
                    playback.session.getController().dispatchMediaButtonEvent(event);
                }
                return true;
            }
        };
        catcher.setFocusable(true);
        catcher.setFocusableInTouchMode(true);
        activity.addContentView(catcher, new android.view.ViewGroup.LayoutParams(1, 1));
        catcher.requestFocus();
    }

    static boolean isMediaKey(int keyCode) {
        switch (keyCode) {
            case android.view.KeyEvent.KEYCODE_MEDIA_PLAY:
            case android.view.KeyEvent.KEYCODE_MEDIA_PAUSE:
            case android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
            case android.view.KeyEvent.KEYCODE_HEADSETHOOK:
            case android.view.KeyEvent.KEYCODE_MEDIA_NEXT:
            case android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS:
            case android.view.KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
            case android.view.KeyEvent.KEYCODE_MEDIA_REWIND:
            case android.view.KeyEvent.KEYCODE_MEDIA_STOP:
                return true;
            default:
                return false;
        }
    }

    // -- calls from Rust ----------------------------------------------------------------------

    /**
     * One entry for everything the Rust side asks for (from any thread).
     * Returns a file descriptor for CALL_OPEN_FD (the caller owns it; -1:
     * it could not be opened), 1 or 0 for CALL_REQUEST_FOCUS, else 0.
     */
    int call(int what, String arg) {
        try {
            switch (what) {
                case CALL_PICK_FOLDER:
                    activity.runOnUiThread(this::pickFolder);
                    return 0;
                case CALL_PICK_FILES:
                    activity.runOnUiThread(this::pickFiles);
                    return 0;
                case CALL_OPEN_FD:
                    return openFd(arg);
                case CALL_REQUEST_FOCUS:
                    return requestFocus() ? 1 : 0;
                case CALL_ABANDON_FOCUS:
                    abandonFocus();
                    return 0;
                case CALL_LEAVE:
                    activity.runOnUiThread(() -> activity.moveTaskToBack(true));
                    return 0;
                case CALL_PLAYBACK:
                    Playback.get(activity).update(arg);
                    askForNotifications(arg);
                    return 0;
                case CALL_OPEN_URL:
                    activity.runOnUiThread(() -> openUrl(arg));
                    return 0;
                case CALL_SCREEN_ON: {
                    // (posted: never waited for - see keep_screen_on in
                    // src/platform/android.rs)
                    boolean on = "1".equals(arg);
                    activity.runOnUiThread(() -> {
                        if (on) {
                            activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                        } else {
                            activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                        }
                    });
                    return 0;
                }
                default:
                    Log.w(TAG, "unknown call " + what);
                    return -1;
            }
        } catch (RuntimeException e) {
            Log.e(TAG, "call " + what + " failed", e);
            return -1;
        }
    }

    /**
     * A link the user tapped (About): the browser opens it. Only the
     * project's own https pages - the app itself has no network permission
     * and opens no connection; the browser does.
     */
    private void openUrl(String url) {
        Uri uri = Uri.parse(url);
        boolean ours = "https".equals(uri.getScheme())
                && ("github.com".equals(uri.getHost()) && uri.getPath() != null
                        && uri.getPath().startsWith("/c0decave/")
                    || "c0decave.github.io".equals(uri.getHost()));
        if (!ours) {
            Log.w(TAG, "not opened: not one of the project's pages");
            return;
        }
        try {
            Intent view = new Intent(Intent.ACTION_VIEW, uri);
            view.addCategory(Intent.CATEGORY_BROWSABLE);
            // (in a task of its own: a browser without one would stack on
            // the player's task - the launcher icon then opened the browser,
            // and a restart of the player cleared it)
            view.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(view);
        } catch (android.content.ActivityNotFoundException e) {
            android.widget.Toast.makeText(activity, "No browser to open " + url,
                    android.widget.Toast.LENGTH_LONG).show();
        }
    }

    private void pickFolder() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        start(intent, REQUEST_FOLDER);
    }

    private void pickFiles() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("audio/*");
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {"audio/*", "application/ogg"});
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        start(intent, REQUEST_FILES);
    }

    private void start(Intent intent, int request) {
        try {
            activity.startActivityForResult(intent, request);
        } catch (RuntimeException e) {
            // (no documents app on this device)
            Log.e(TAG, "no picker", e);
            event(EVENT_PICKED, -1, 0, picks.incrementAndGet(), 0, "");
        }
    }

    private int openFd(String uri) {
        if (uri == null) {
            return -1;
        }
        long asked = SystemClock.uptimeMillis();
        CancellationSignal signal = new CancellationSignal();
        Handler main = new Handler(Looper.getMainLooper());
        Runnable cancel = signal::cancel;
        main.postDelayed(cancel, OPEN_CANCEL_MS);
        try {
            ParcelFileDescriptor pfd =
                    activity.getContentResolver().openFileDescriptor(Uri.parse(uri), "r", signal);
            long took = SystemClock.uptimeMillis() - asked;
            if (took > SLOW_QUERY_MS) {
                Log.w(TAG, "the provider took " + took + " ms to open a document");
            }
            return pfd == null ? -1 : pfd.detachFd();
        } catch (Exception e) {
            Log.w(TAG, "cannot open " + (debuggable ? uri : "a document") + ": " + e);
            return -1;
        } finally {
            main.removeCallbacks(cancel);
        }
    }

    // -- the pickers' answers -----------------------------------------------------------------

    void onActivityResult(int request, int result, Intent data) {
        if (request != REQUEST_FOLDER && request != REQUEST_FILES) {
            return;
        }
        int pick = picks.incrementAndGet();
        if (result != Activity.RESULT_OK || data == null) {
            // (nothing chosen: an empty last batch)
            event(EVENT_PICKED, 0, 0, pick, 0, "");
            return;
        }
        keepPermission(data, request == REQUEST_FOLDER);
        // (a folder is read off the main thread: it may hold thousands, and
        // a busy provider answers slowly)
        Thread reader = new Thread(() -> {
            Batches batches = new Batches(pick);
            long started = SystemClock.uptimeMillis();
            Log.i(TAG, "pick " + pick + ": reading " + (request == REQUEST_FOLDER ? "a folder" : "the files"));
            try {
                if (request == REQUEST_FOLDER) {
                    listTree(data.getData(), batches);
                } else {
                    listFiles(data, batches);
                }
            } catch (RuntimeException e) {
                Log.e(TAG, "reading the choice failed", e);
            }
            batches.last();
            Log.i(TAG, "pick " + pick + ": " + batches.total + " tracks in "
                    + (SystemClock.uptimeMillis() - started) + " ms"
                    + (batches.current() ? "" : " (a newer pick came)"));
        }, "amp-picked");
        reader.start();
    }

    /**
     * The read permission for what was picked, kept across restarts (the
     * player opens the same tracks at the next start, nothing to pick
     * again); the ones kept for earlier picks are given back (Android
     * keeps a limited number for an app).
     */
    private void keepPermission(Intent data, boolean folder) {
        ContentResolver resolver = activity.getContentResolver();
        java.util.HashSet<Uri> keep = new java.util.HashSet<>();
        if (folder || data.getClipData() == null) {
            if (data.getData() != null) {
                keep.add(data.getData());
            }
        } else {
            ClipData clip = data.getClipData();
            for (int i = 0; i < clip.getItemCount(); i++) {
                if (clip.getItemAt(i).getUri() != null) {
                    keep.add(clip.getItemAt(i).getUri());
                }
            }
        }
        int kept = 0;
        for (Uri uri : keep) {
            try {
                resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                kept++;
            } catch (RuntimeException e) {
                // (a provider that gives no lasting permission: it plays
                // now, and must be picked again after a restart)
                Log.w(TAG, "no lasting permission for " + (debuggable ? uri : "a document") + ": " + e);
            }
        }
        for (android.content.UriPermission old : resolver.getPersistedUriPermissions()) {
            if (!keep.contains(old.getUri())) {
                try {
                    resolver.releasePersistableUriPermission(old.getUri(), Intent.FLAG_GRANT_READ_URI_PERMISSION);
                } catch (RuntimeException e) {
                    Log.w(TAG, "an old permission could not be given back: " + e);
                }
            }
        }
        Log.i(TAG, "lasting read permission for " + kept + " of " + keep.size());
    }

    private boolean askedForNotifications;

    /**
     * Android 13+: the playback's notification needs POST_NOTIFICATIONS -
     * asked for once, when music first plays (the media controls work
     * without it, the notification is only not shown).
     */
    private void askForNotifications(String line) {
        if (Build.VERSION.SDK_INT < 33 || askedForNotifications || line == null || !line.startsWith("3\t")) {
            return;
        }
        askedForNotifications = true;
        if (activity.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)
                != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            activity.runOnUiThread(() -> activity.requestPermissions(
                    new String[] {android.Manifest.permission.POST_NOTIFICATIONS}, 4203));
        }
    }

    /**
     * How the process ended last time (Android 11+): in the log, and - a
     * crash or an ANR - on the screen, so that a report says what it was.
     */
    void reportLastExit() {
        if (Build.VERSION.SDK_INT < 30) {
            return;
        }
        try {
            android.app.ActivityManager manager = activity.getSystemService(android.app.ActivityManager.class);
            if (manager == null) {
                return;
            }
            java.util.List<android.app.ApplicationExitInfo> exits =
                    manager.getHistoricalProcessExitReasons(activity.getPackageName(), 0, 3);
            for (android.app.ApplicationExitInfo exit : exits) {
                Log.i(TAG, "an earlier exit: reason " + exit.getReason() + " (" + exit.getDescription()
                        + "), status " + exit.getStatus() + ", importance " + exit.getImportance()
                        + ", " + (System.currentTimeMillis() - exit.getTimestamp()) / 1000 + " s ago");
            }
            if (!exits.isEmpty()) {
                android.app.ApplicationExitInfo last = exits.get(0);
                String what = null;
                switch (last.getReason()) {
                    case android.app.ApplicationExitInfo.REASON_CRASH:
                        what = "crashed (Java)";
                        break;
                    case android.app.ApplicationExitInfo.REASON_CRASH_NATIVE:
                        what = "crashed (native)";
                        break;
                    case android.app.ApplicationExitInfo.REASON_ANR:
                        what = "stopped answering (ANR)";
                        break;
                    default:
                        break;
                }
                if (what != null) {
                    event(EVENT_NOTE, 0, 0, 0, 0, "The app " + what + " last time"
                            + (last.getDescription() == null ? "" : ": " + last.getDescription()));
                }
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "the earlier exits could not be read: " + e);
        }
    }

    /**
     * The tracks of one pick, to the Rust side in batches: EVENT_PICKED with
     * a = the batch's tracks, b = 1 while more follow (0: the last), c = the
     * pick, d = the tracks so far.
     */
    private final class Batches {
        final int pick;
        final StringBuilder out = new StringBuilder();
        int inBatch;
        int total;
        int sent;
        long since = SystemClock.uptimeMillis();

        Batches(int pick) {
            this.pick = pick;
        }

        /** Whether this pick is still the latest. */
        boolean current() {
            return picks.get() == pick;
        }

        void add(Uri uri, String folder, String name, long size) {
            line(out, uri.toString(), folder, name, size);
            inBatch++;
            total++;
            int batch = sent == 0 ? BATCH_FIRST : BATCH_MORE;
            if (inBatch >= batch || SystemClock.uptimeMillis() - since >= BATCH_MS) {
                send(true);
            }
        }

        void send(boolean more) {
            if (!current()) {
                return;
            }
            event(EVENT_PICKED, inBatch, more ? 1 : 0, pick, total, out.toString());
            Log.i(TAG, "pick " + pick + ": " + total + " tracks so far" + (more ? "" : ", done"));
            out.setLength(0);
            inBatch = 0;
            sent++;
            since = SystemClock.uptimeMillis();
        }

        void last() {
            send(false);
        }
    }

    /**
     * One line a track: uri, tab, folder ("" at the top), tab, name, tab,
     * the size the provider gives (-1: none).
     */
    private static void line(StringBuilder out, String uri, String folder, String name, long size) {
        out.append(clean(uri)).append('\t').append(clean(folder)).append('\t').append(clean(name))
                .append('\t').append(size).append('\n');
    }

    private static String clean(String text) {
        return text == null ? "" : text.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ');
    }

    private void listFiles(Intent data, Batches batches) {
        ClipData clip = data.getClipData();
        if (clip != null) {
            for (int i = 0; i < clip.getItemCount() && batches.total < MAX_TRACKS; i++) {
                Uri uri = clip.getItemAt(i).getUri();
                if (uri != null && batches.current()) {
                    batches.add(uri, "", displayName(uri), -1);
                }
            }
        } else if (data.getData() != null) {
            batches.add(data.getData(), "", displayName(data.getData()), -1);
        }
    }

    private String displayName(Uri uri) {
        try (Cursor cursor = activity.getContentResolver().query(
                uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) {
                return cursor.getString(0);
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "no name for " + (debuggable ? uri : "a document") + ": " + e.getClass().getSimpleName());
        }
        String last = uri.getLastPathSegment();
        return last == null ? "track" : last;
    }

    /** Every audio document below the tree, breadth first. */
    private void listTree(Uri tree, Batches batches) {
        if (tree == null) {
            return;
        }
        ContentResolver resolver = activity.getContentResolver();
        String[] columns = {
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        };
        ArrayDeque<String[]> folders = new ArrayDeque<>();
        // (document id, the folder's path below the tree, depth)
        folders.add(new String[] {DocumentsContract.getTreeDocumentId(tree), "", "0"});
        while (!folders.isEmpty() && batches.total < MAX_TRACKS && batches.current()) {
            String[] folder = folders.poll();
            int depth = Integer.parseInt(folder[2]);
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, folder[0]);
            long asked = SystemClock.uptimeMillis();
            try (Cursor cursor = resolver.query(children, columns, null, null, null)) {
                long took = SystemClock.uptimeMillis() - asked;
                if (took > SLOW_QUERY_MS) {
                    Log.w(TAG, "a folder's listing took " + took + " ms (a busy provider)");
                }
                while (cursor != null && cursor.moveToNext() && batches.total < MAX_TRACKS) {
                    if (!batches.current()) {
                        return;
                    }
                    String id = cursor.getString(0);
                    String name = cursor.isNull(1) ? "" : cursor.getString(1);
                    String mime = cursor.isNull(2) ? "" : cursor.getString(2);
                    if (DocumentsContract.Document.MIME_TYPE_DIR.equals(mime)) {
                        if (depth < MAX_DEPTH) {
                            String path = folder[1].isEmpty() ? name : folder[1] + "/" + name;
                            folders.add(new String[] {id, path, String.valueOf(depth + 1)});
                        }
                    } else if (isAudio(mime, name)) {
                        long size = cursor.isNull(3) ? -1 : cursor.getLong(3);
                        batches.add(DocumentsContract.buildDocumentUriUsingTree(tree, id),
                                folder[1], name, size);
                    }
                }
            } catch (RuntimeException e) {
                Log.w(TAG, "cannot list a folder (" + logName(folder[1]) + "): " + e);
            }
        }
    }

    /** By MIME type, and by the name's ending where a provider knows none. */
    private static boolean isAudio(String mime, String name) {
        if (mime.startsWith("audio/") || mime.equals("application/ogg")) {
            return true;
        }
        String lower = name.toLowerCase(Locale.ROOT);
        for (String ending : new String[] {
            ".mp3", ".flac", ".ogg", ".oga", ".opus", ".m4a", ".m4b", ".aac", ".wav", ".aiff",
            ".aif", ".caf", ".mka", ".weba",
        }) {
            if (lower.endsWith(ending)) {
                return true;
            }
        }
        return false;
    }

    // -- audio focus --------------------------------------------------------------------------

    private boolean requestFocus() {
        AudioManager manager = (AudioManager) activity.getSystemService(Context.AUDIO_SERVICE);
        if (manager == null) {
            return true;
        }
        if (focusRequest == null) {
            focusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build())
                    .setOnAudioFocusChangeListener(focusListener,
                            new Handler(Looper.getMainLooper()))
                    .build();
        }
        boolean granted = manager.requestAudioFocus(focusRequest)
                == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        if (granted) {
            watchNoisy(true);
        }
        return granted;
    }

    private void abandonFocus() {
        AudioManager manager = (AudioManager) activity.getSystemService(Context.AUDIO_SERVICE);
        if (manager != null && focusRequest != null) {
            manager.abandonAudioFocusRequest(focusRequest);
        }
        watchNoisy(false);
    }

    /** Headphones pulled out: the music does not go on from the speaker. */
    private synchronized void watchNoisy(boolean on) {
        if (on == noisyRegistered) {
            return;
        }
        if (on) {
            IntentFilter filter = new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
            if (Build.VERSION.SDK_INT >= 33) {
                activity.registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED);
            } else {
                activity.registerReceiver(noisyReceiver, filter);
            }
        } else {
            activity.unregisterReceiver(noisyReceiver);
        }
        noisyRegistered = on;
    }

    void release() {
        try {
            abandonFocus();
        } catch (RuntimeException e) {
            Log.w(TAG, "release: " + e);
        }
    }
}
