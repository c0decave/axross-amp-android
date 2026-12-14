package io.github.c0decave.axrossamp;

import static io.github.c0decave.axrossamp.ServicePlan.NONE;
import static io.github.c0decave.axrossamp.ServicePlan.PAUSED;
import static io.github.c0decave.axrossamp.ServicePlan.PLAYING;
import static io.github.c0decave.axrossamp.ServicePlan.STOPPED;

import io.github.c0decave.axrossamp.ServicePlan.Step;

/**
 * ServicePlan's decisions on the JVM: no Android, no test library (nothing
 * to add to Gradle's verified dependencies). scripts/ci/java-tests.sh
 * compiles it with ServicePlan.java and runs it; it fails with the first
 * check that does not hold.
 */
public final class ServicePlanTest {
    private static int checks;

    private static void check(boolean ok, String what) {
        checks++;
        if (!ok) {
            throw new AssertionError(what);
        }
    }

    private static void step(ServicePlan plan, int state, Step want, String what) {
        Step got = plan.follow(state);
        check(got == want, what + ": " + want + " wanted, " + got + " came");
    }

    /** A plan whose service runs, in the foreground, playing. */
    private static ServicePlan playing() {
        ServicePlan plan = new ServicePlan();
        step(plan, PLAYING, Step.START, "the first play starts the service");
        plan.starting();
        plan.started();
        step(plan, PLAYING, Step.FOREGROUND, "playing on: the same service");
        return plan;
    }

    /**
     * CI run 48647501898, API 34: the list ended just as a new one was
     * handed over and played. The service must stay - not be ended, and
     * not be "shown" while it is being destroyed.
     */
    static void aHandoverAtTheListsEndKeepsTheService() {
        ServicePlan plan = playing();
        step(plan, STOPPED, Step.END_LATER, "the list's end: the end waits");
        int token = plan.endToken();
        step(plan, PLAYING, Step.FOREGROUND, "the new list plays: the same service, no new start");
        check(!plan.endDue(token), "the end that waited is void: the music plays");
        check(plan.wanted(), "the service is still wanted");
        step(plan, PLAYING, Step.FOREGROUND, "and plays on in it");
        check(!plan.shown(PLAYING), "the app shown: nothing to start, the service is there");
    }

    /** Nothing played again in time: the service ends, and the next play starts a new one. */
    static void anEndInItsTimeAndANewStartAfter() {
        ServicePlan plan = playing();
        step(plan, STOPPED, Step.END_LATER, "the list's end");
        step(plan, STOPPED, Step.NOTHING, "told again: still the one end");
        int token = plan.endToken();
        check(plan.endDue(token), "its time: the service ends");
        check(!plan.wanted(), "a service asked to end is gone for the plan at once");
        check(!plan.endDue(token), "an end comes once");
        // (the old object may not be destroyed yet: playing now must start
        // a new service, never only show the one that is going)
        step(plan, PLAYING, Step.START, "playing after the end: a new start");
    }

    /** STOPPED, PLAYING, STOPPED: the first end's timer must not end the second one early. */
    static void anOlderEndsTimerDoesNothing() {
        ServicePlan plan = playing();
        step(plan, STOPPED, Step.END_LATER, "an end");
        int first = plan.endToken();
        step(plan, PLAYING, Step.FOREGROUND, "played again");
        step(plan, STOPPED, Step.END_LATER, "another end");
        int second = plan.endToken();
        check(first != second, "each end its own token");
        check(!plan.endDue(first), "the first end's timer: nothing");
        check(plan.wanted(), "the service stays for the second end's time");
        check(plan.endDue(second), "the second end's timer: the end");
    }

    /** Paused: out of the foreground, kept; a pause voids a waiting end too. */
    static void pausedKeepsTheService() {
        ServicePlan plan = playing();
        step(plan, PAUSED, Step.BACKGROUND, "paused: out of the foreground");
        step(plan, PLAYING, Step.FOREGROUND, "played again: the same service");
        step(plan, STOPPED, Step.END_LATER, "stopped");
        int token = plan.endToken();
        step(plan, PAUSED, Step.BACKGROUND, "paused within the end's time");
        check(!plan.endDue(token), "the end is void");
        check(plan.wanted(), "the service stays");
    }

    /** No service: a pause or a stop asks for nothing. */
    static void nothingWithoutAService() {
        ServicePlan plan = new ServicePlan();
        step(plan, NONE, Step.NOTHING, "nothing to play, no service");
        step(plan, PAUSED, Step.NOTHING, "paused, no service");
        step(plan, STOPPED, Step.NOTHING, "stopped, no service");
    }

    /** Android refused the start (the background): told, and the app shown starts it. */
    static void aRefusedStartIsToldAndMadeGoodWhenShown() {
        ServicePlan plan = new ServicePlan();
        step(plan, PLAYING, Step.START, "play");
        plan.starting();
        plan.startRefused(false);
        check(plan.refused(), "the refusal is kept");
        check(!plan.wanted(), "no service");
        // (the music is paused for it; had it played on, the app shown
        // would start the service)
        check(plan.shown(PLAYING), "shown, playing, no service: start now");
        check(!plan.shown(PAUSED), "shown, paused: nothing to start");
        step(plan, PAUSED, Step.NOTHING, "paused for the refusal: no service to change");
        step(plan, PLAYING, Step.START, "the user's play: a start again");
        plan.starting();
        plan.started();
        check(!plan.refused(), "in the foreground: the refusal made good");
    }

    /** Only the return to the foreground was refused: the service object stays. */
    static void aRefusedReturnKeepsTheService() {
        ServicePlan plan = playing();
        step(plan, PAUSED, Step.BACKGROUND, "paused");
        step(plan, PLAYING, Step.FOREGROUND, "played from the background");
        plan.startRefused(true);
        check(plan.wanted(), "the service is still there");
        step(plan, PAUSED, Step.BACKGROUND, "paused for it: out of the foreground, kept");
    }

    /** The service destroyed by the system, or its notification swiped away. */
    static void destroyedOrDismissed() {
        ServicePlan plan = playing();
        plan.destroyed();
        check(!plan.wanted(), "destroyed: gone");
        check(plan.shown(PLAYING), "shown again while playing: started anew");
        step(plan, PLAYING, Step.START, "playing: started anew");
        plan.starting();
        plan.started();
        check(!plan.dismissed(PLAYING), "playing: a swipe ends nothing");
        step(plan, PAUSED, Step.BACKGROUND, "paused");
        check(plan.dismissed(PAUSED), "paused, swiped away: the service ends");
        check(!plan.wanted(), "and is gone");
        check(!plan.dismissed(PAUSED), "swiped again: no service to end");
        step(plan, STOPPED, Step.NOTHING, "no service: nothing");
    }

    /** Stopped before the started service was there: it ends at its onStartCommand. */
    static void stoppedBeforeTheServiceCame() {
        ServicePlan plan = new ServicePlan();
        step(plan, PLAYING, Step.START, "play");
        plan.starting();
        step(plan, STOPPED, Step.END_LATER, "stopped at once");
        check(plan.wanted(), "within the end's time: wanted");
        check(plan.endDue(plan.endToken()), "the end's time");
        check(!plan.wanted(), "its onStartCommand, later: not wanted, it ends");
    }

    /**
     * Review 2026-12-14: a call or an alarm takes the sound for a moment.
     * Paused as any pause, the service left the foreground - and Android
     * 12+ refused it the way back when the music was to play on. Paused
     * for a moment only, it stays in the foreground.
     */
    static void pausedForAMomentStaysInTheForeground() {
        ServicePlan plan = playing();
        Step got = plan.follow(PAUSED, true);
        check(got == Step.HOLD, "paused for a moment: the service holds its foreground, " + got + " came");
        check(plan.holding(), "holding");
        int token = plan.holdToken();
        check(plan.follow(PAUSED, true) == Step.NOTHING, "told again: the one hold");
        check(plan.holdToken() == token, "its token kept");
        check(plan.follow(PLAYING, false) == Step.FOREGROUND, "the sound is back: the same service, never left");
        check(!plan.holding(), "no hold while it plays");
        check(!plan.holdDue(token), "the hold's timer finds music: nothing");
        check(plan.wanted(), "the service is there");
    }

    /** A moment that becomes long, or the user's own pause in it: out of the foreground. */
    static void aHoldEndsInItsTimeOrWithTheUsersPause() {
        ServicePlan plan = playing();
        check(plan.follow(PAUSED, true) == Step.HOLD, "a hold");
        int first = plan.holdToken();
        check(plan.follow(PAUSED, false) == Step.BACKGROUND, "the user's pause in it: out of the foreground");
        check(!plan.holding(), "no hold any more");
        check(!plan.holdDue(first), "its timer: nothing");
        check(plan.follow(PLAYING, false) == Step.FOREGROUND, "played");
        check(plan.follow(PAUSED, true) == Step.HOLD, "another hold");
        int second = plan.holdToken();
        check(first != second, "each hold its own token");
        check(!plan.holdDue(first), "the first hold's timer: nothing");
        check(plan.holdDue(second), "its time: out of the foreground now");
        check(!plan.holdDue(second), "once");
        check(plan.wanted(), "the service stays, as for a pause");
        // (stopped in a hold: the end waits as ever, the hold is over)
        check(plan.follow(PLAYING, false) == Step.FOREGROUND, "played");
        check(plan.follow(PAUSED, true) == Step.HOLD, "a hold");
        int third = plan.holdToken();
        check(plan.follow(STOPPED, false) == Step.END_LATER, "stopped: the end waits");
        check(!plan.holdDue(third), "no hold");
        // (swiped away, destroyed, refused: no hold left behind)
        plan = playing();
        check(plan.follow(PAUSED, true) == Step.HOLD, "a hold");
        check(plan.dismissed(PAUSED), "swiped away: the service ends");
        check(!plan.holding(), "and no hold");
        plan = playing();
        check(plan.follow(PAUSED, true) == Step.HOLD, "a hold");
        plan.destroyed();
        check(!plan.holding() && !plan.holdDue(plan.holdToken()), "destroyed: no hold");
        // (no service: nothing to hold)
        plan = new ServicePlan();
        check(plan.follow(PAUSED, true) == Step.NOTHING, "no service: nothing");
        check(!plan.holding(), "and no hold");
        // (a pause that is no moment: as before)
        plan = playing();
        step(plan, PAUSED, Step.BACKGROUND, "a plain pause: out of the foreground");
    }

    public static void main(String[] args) {
        aHandoverAtTheListsEndKeepsTheService();
        anEndInItsTimeAndANewStartAfter();
        anOlderEndsTimerDoesNothing();
        pausedKeepsTheService();
        nothingWithoutAService();
        aRefusedStartIsToldAndMadeGoodWhenShown();
        aRefusedReturnKeepsTheService();
        destroyedOrDismissed();
        stoppedBeforeTheServiceCame();
        pausedForAMomentStaysInTheForeground();
        aHoldEndsInItsTimeOrWithTheUsersPause();
        System.out.println("ServicePlanTest: " + checks + " checks held");
    }
}
