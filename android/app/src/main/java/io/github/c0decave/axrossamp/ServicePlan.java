package io.github.c0decave.axrossamp;

/**
 * What the playback service ({@link PlaybackService}) is to do as the
 * player's state changes: the decisions alone, with no Android class in
 * them, so that they are tested on the JVM (ServicePlanTest, run by
 * scripts/ci/java-tests.sh). Main thread only.
 *
 * The race it closes (CI run 48647501898, API 34): a list ended - the state
 * "stopped" - just as a new one was handed over and played. The service was
 * ended at once (stopSelf), and when "playing" came a moment later the
 * service object was still there - its onDestroy not yet called - so it was
 * only told to show itself, and then destroyed. The music played on without
 * a foreground service; every later start came from the background, which
 * Android 12+ refuses (ForegroundServiceStartNotAllowedException), and with
 * the screen off the process was frozen, the music with it.
 *
 * Now:
 * - an end waits {@link #END_DELAY_MS}: playing again in that time keeps the
 *   same service in the foreground, only what it shows changes - a handover
 *   never needs a new start;
 * - a service asked to end counts as gone at once: playing after that
 *   starts a new one, not a service that is about to be destroyed;
 * - a start the system refuses is told ({@link #startRefused}): the music
 *   is paused and the user told why - a player playing on into a frozen
 *   process is what must not be;
 * - the activity shown again with music playing and no service: started
 *   then ({@link #shown}), where Android allows it.
 */
final class ServicePlan {
    // PlaybackState's states, as the Rust side counts them (Playback's)
    static final int NONE = 0;
    static final int STOPPED = 1;
    static final int PAUSED = 2;
    static final int PLAYING = 3;

    /** How long the service stays after the music stopped (the list's end, nothing to play). */
    static final long END_DELAY_MS = 5_000;

    enum Step {
        /** Nothing for the service (there is none, or it is as it should be). */
        NOTHING,
        /** Start the service (startForegroundService), then {@link #started} or {@link #startRefused}. */
        START,
        /** The running service in the foreground, with what plays now. */
        FOREGROUND,
        /** The running service out of the foreground (paused), its notification kept. */
        BACKGROUND,
        /** End the service after {@link #END_DELAY_MS}: {@link #endDue} with {@link #endToken}. */
        END_LATER,
    }

    /** A service is there or on its way, and not asked to end. */
    private boolean service;
    /** An end waits for its time. */
    private boolean endPending;
    /** Which end waits (an older timer finds a newer token and does nothing). */
    private int endToken;
    /** The last start or return to the foreground was refused, not since made good. */
    private boolean refused;

    /** The player's state changed (or was told again). */
    Step follow(int state) {
        if (state == PLAYING) {
            endPending = false;
            return service ? Step.FOREGROUND : Step.START;
        }
        if (!service) {
            return Step.NOTHING;
        }
        if (state == PAUSED) {
            endPending = false;
            return Step.BACKGROUND;
        }
        // (stopped, nothing to play: the end waits - unless one already does)
        if (endPending) {
            return Step.NOTHING;
        }
        endPending = true;
        endToken++;
        return Step.END_LATER;
    }

    /** The token of the end that waits now. */
    int endToken() {
        return endToken;
    }

    /** The time of the end with this token has come: true - end the service now. */
    boolean endDue(int token) {
        if (!endPending || token != endToken) {
            return false;
        }
        endPending = false;
        service = false;
        return true;
    }

    /** The start was asked for (before startForegroundService: its service counts from now on). */
    void starting() {
        service = true;
    }

    /** The service came to the foreground: what was refused is made good. */
    void started() {
        refused = false;
    }

    /**
     * Android refused the start, or the return to the foreground (the
     * caller pauses the music and says why - every time: playing on
     * without the service is what must not be).
     *
     * @param serviceLives the service object is still there (only its
     *     return to the foreground was refused): it stays, out of the
     *     foreground
     */
    void startRefused(boolean serviceLives) {
        if (!serviceLives) {
            service = false;
            endPending = false;
        }
        refused = true;
    }

    /** A start or a return to the foreground was refused and not made good since. */
    boolean refused() {
        return refused;
    }

    /** Is the service still wanted (its onStartCommand: or else it ends at once)? */
    boolean wanted() {
        return service;
    }

    /** The notification was swiped away: true - end the service now (not while playing). */
    boolean dismissed(int state) {
        if (state == PLAYING || !service) {
            return false;
        }
        service = false;
        endPending = false;
        return true;
    }

    /** The service was destroyed without being asked to (the system's doing). */
    void destroyed() {
        service = false;
        endPending = false;
    }

    /**
     * The activity is shown (a moment Android 12+ allows a start in): true
     * - start the service now, the music plays and has none.
     */
    boolean shown(int state) {
        return state == PLAYING && !service;
    }
}
