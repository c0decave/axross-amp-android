#!/usr/bin/env bash
# The emulator's smoke test (CI; any device or emulator `adb` sees will do):
#   scripts/smoke_test.sh path/to/app-debug.apk [output-dir]
#
# Installs the APK, starts the activity and waits for the line the app
# writes when its first frame is drawn ("first frame", tag axrossamp). Then
# the app must stay alive and answering through:
#
#   - touches, a rotation, a trip to the home screen and back (the window's
#     surface lost and made anew: "frame after resume");
#   - a rotation loop and a pause/resume loop;
#   - music played - files handed over as if picked (the debug APK's
#     amp.paths extra), one of them still being copied in while it is
#     picked: it must be passed over ("still being copied"), the others
#     opened ("done in"), and nothing may block the main thread;
#   - the music playing on in the background (60 s, then 300 s in all) and
#     with the screen off (the media session's state, the position going
#     on); the media keys in the background (pause, play, fast forward and
#     rewind by 15 s, play/pause, next, previous); a restart after a
#     force-stop and after the process was killed brings the list and the
#     track back without a pick ("restored:");
#   - the activity destroyed (started anew with CLEAR_TASK: the process
#     must end and start fresh) and, from Android 12 on, bold text switched
#     on and off (no new activity at all);
#   - the controls in portrait and landscape (scripts/ci/controls.sh): in
#     place, inside the safe area, 48 dp, not overlapping, each tapped and
#     doing its work; the list of faces and About in both orientations, a
#     link in About going to the browser only when tapped; turned while
#     playing and while paused: the same process, playback not opened
#     again, the position and the state kept;
#   - an overlay changed (the navigation mode, or the cutout's emulation on
#     Android 9: the activity is made anew by Android): in front and
#     playing, the app back by itself, playing on; in the background, it
#     stays behind, its state saved;
#   - a monkey: random touches and keys within the app, seed logged;
#   - all of it offline (airplane mode, no Wi-Fi, no mobile data), and the
#     app with no network permission, no socket, not in the inet group.
#
# After every step: no ANR, no crash, no panic, no blocked main thread in
# the log, the process not "not responding".
#
# With the renderer the app chooses by itself first (Vulkan, else OpenGL
# ES); if that does not get to a first frame, once more with OpenGL ES
# forced - an emulator's Vulkan is not a phone's. Which one worked is said,
# and a fallback is a warning in the job, not a silent pass.
#
# Leaves logcat.txt, app-log.txt and screen-*.png in the output directory.
set -u

APK=${1:?the APK to test}
OUT=${2:-smoke-output}
PACKAGE=${AMP_PACKAGE:-io.github.c0decave.axrossamp.debug}
ACTIVITY=io.github.c0decave.axrossamp.MainActivity
FIRST_FRAME_SECONDS=${AMP_FIRST_FRAME_SECONDS:-120}
ALIVE_SECONDS=${AMP_ALIVE_SECONDS:-15}
LOOPS=${AMP_LOOPS:-8}
MONKEY_EVENTS=${AMP_MONKEY_EVENTS:-1500}
SEED=${AMP_SEED:-$(( $(date +%s) % 100000 ))}
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

mkdir -p "$OUT"

# Every adb call has a time limit: an emulator whose GPU translation hangs
# leaves adb waiting for ever, and the job would end at its own time limit
# with nothing said.
ADB_TIMEOUT=${AMP_ADB_TIMEOUT:-60}
ADB_BIN=$(command -v adb) || { echo "smoke: no adb on PATH"; exit 1; }
adb() { timeout --kill-after=10 "$ADB_TIMEOUT" "$ADB_BIN" "$@"; }

say() { printf '%s\n' "smoke: $*"; }
. "$(dirname "${BASH_SOURCE[0]}")/ci/controls.sh"

app_log() { adb logcat -d -s axrossamp:V 2>/dev/null; }

app_pid() { adb shell pidof "$PACKAGE" 2>/dev/null | tr -d '\r' | awk '{print $1}'; }

API=$(adb shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r')

# Waits until the app's log has a line with $1, at most $2 seconds.
wait_for_line() {
    local needle=$1 seconds=$2 waited=0
    while [ "$waited" -lt "$seconds" ]; do
        if app_log | grep -q -- "$needle"; then
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
    done
    return 1
}

# Waits (at most $1 s) until the app's running process has said
# "restored:" - its own line, told by its pid (logcat's third field): a line
# of an earlier process does not count, and one said before the caller's
# start does - the system or the monkey may have started the app again
# already (CI run 48647501898, API 34: the monkey's relaunch said
# "restored:" before the log was cleared, and the step's own start only
# reached the running activity, "result code=3"). Never clear the log
# between the end and this wait.
wait_restored() {
    local seconds=$1 waited=0 now
    while [ "$waited" -lt "$seconds" ]; do
        now=$(app_pid)
        if [ -n "$now" ] && restored_line "$now" | grep -q .; then
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
    done
    return 1
}

# The "restored:" line of process $1 (none: nothing).
restored_line() {
    app_log | tr -d '\r' | awk -v p="$1" '$3 == p && /restored:/' | tail -n 1
}

screenshot() {
    adb exec-out screencap -p > "$OUT/screen-$1.png" 2>/dev/null || true
}

# No ANR, crash, panic or blocked main thread so far ($1: the step).
healthy() {
    local step=$1 found
    found=$(adb logcat -d -b crash 2>/dev/null | grep -E -B2 -A8 "$PACKAGE" | head -n 30)
    if [ -n "$found" ]; then
        say "after '$step': the crash log says"
        printf '%s\n' "$found"
        return 1
    fi
    # (the app's own: a Java crash whose "Process:" line names it, an ANR in
    # it, a native crash's "Fatal signal ... (package)", its own panic or
    # blocked-main-thread lines - not another app's crash, whose lines the
    # app's interleaved ones used to drag in)
    found=$( {
        adb logcat -d 2>/dev/null | grep -E -A1 "FATAL EXCEPTION" | grep -E -B1 "Process: $PACKAGE"
        adb logcat -d 2>/dev/null | grep -E -A4 "ANR in $PACKAGE"
        # (the native thread's name is cut to 15 characters: axrossamp.debug)
        adb logcat -d 2>/dev/null | grep -E "Fatal signal.*(axrossamp|$PACKAGE)"
        adb logcat -d -s axrossamp:V 2>/dev/null | grep -E "panic:|main thread has been blocked"
    } | head -n 30)
    if [ -n "$found" ]; then
        say "after '$step': the log says"
        printf '%s\n' "$found"
        return 1
    fi
    if adb shell dumpsys activity processes 2>/dev/null | grep -A20 "$PACKAGE" | grep -q "notResponding=true"; then
        say "after '$step': the process is not responding"
        return 1
    fi
    return 0
}

# Why the app's process went (on a failure): the system's event log for it
# (killed, died, low memory), its process record, the low-memory killer.
gone_why() {
    adb logcat -d -b events 2>/dev/null | tr -d '\r' \
        | grep -E "am_kill|am_proc_died|am_low_memory|am_anr|am_crash|am_proc_start|am_proc_bound" \
        | grep -E "$PACKAGE|axross" | tail -n 8 | sed 's/^/smoke:   events: /'
    adb logcat -d -b events 2>/dev/null | tr -d '\r' | grep -E "am_low_memory" | tail -n 2 | sed 's/^/smoke:   events: /'
    adb logcat -d 2>/dev/null | tr -d '\r' | grep -iE "lowmemorykiller|lmkd" | tail -n 4 | sed 's/^/smoke:   lmk: /'
    adb shell dumpsys activity processes </dev/null 2>/dev/null | tr -d '\r' | grep -A3 "$PACKAGE" | head -n 8 | sed 's/^/smoke:   /'
}

# Why the app's process died (a crash, a kill, or its own deliberate end):
# the crash buffer (tombstones' summaries, Java crashes), the main log's
# fatal signals, crashes and kills, the event log (gone_why) and, after a
# monkey, its own last lines - all as "smoke:" lines, so the job's
# annotations show them (the logs themselves cannot be downloaded here).
died_why() {
    adb logcat -d -b crash 2>/dev/null | tr -d '\r' | tail -n 30 | sed 's/^/smoke:   crash: /'
    adb logcat -d 2>/dev/null | tr -d '\r' \
        | grep -E "Fatal signal|DEBUG +:|libc +:|AndroidRuntime: (FATAL|Process)|ActivityManager: (Process .*axrossamp.* has died|Killing [0-9]+:io\.github\.c0decave)|lowmemorykiller|lmkd|axrossamp.*(panic|made anew|leaving the process|destroyed|too often)" \
        | tail -n 25 | sed 's/^/smoke:   log: /'
    gone_why
    # (who finished or destroyed the activity, and why: the window
    # manager's events carry the reason - "app-request", "remove-task" ...)
    adb logcat -d -b events 2>/dev/null | tr -d '\r' \
        | grep -E "wm_finish_activity|wm_destroy_activity|wm_task_removed|wm_task_moved|wm_task_to_front|wm_create_activity|wm_set_resumed_activity|wm_on_destroy_called|wm_stop_activity" \
        | grep -E "axross|nexuslauncher|launcher" | tail -n 25 | sed 's/^/smoke:   events: /'
    adb shell dumpsys activity recents </dev/null 2>/dev/null | tr -d '\r' | grep -E "Recent #|realActivity|affinity" | head -n 12 | sed 's/^/smoke:   recents: /'
    if [ -n "${1:-}" ] && [ -f "$1" ]; then
        # (the monkey's last events before it gave up - it logs each with -v -v)
        grep -v -E "^ *(arg=|data=)" "$1" | grep -E -B25 "crashed at event|CRASH|NOT RESPONDING|Monkey aborted" | grep -v "Free RAM\|K: \|RAM:" | tail -n 30 | sed 's/^/smoke:   monkey: /'
        tail -n 6 "$1" | sed 's/^/smoke:   monkey: /'
    fi
    return 0
}

# The app's media session as `dumpsys media_session` shows it: its
# PlaybackState line, its state (2 paused, 3 playing), its position (ms).
session_line() {
    adb shell dumpsys media_session 2>/dev/null | tr -d '\r' \
        | awk -v p="package=$PACKAGE" 'index($0, p) { f = 1 } f && /state=PlaybackState/ { print; exit }'
}
# (the state as a number - "state=3", or "state=PLAYING(3)" from Android 14)
session_state() { session_line | grep -oE '\{state=[^,]*' | grep -oE '[0-9]+' | tail -n 1; }
# (the position right after the state - not the "buffered position" after it)
session_position() { session_line | sed -n 's/.*{state=[^,]*, position=\([0-9]*\).*/\1/p'; }

# Waits until the session's state is $1, at most $2 seconds.
wait_state() {
    local want=$1 seconds=$2 waited=0
    while [ "$waited" -lt "$seconds" ]; do
        [ "$(session_state)" = "$want" ] && return 0
        sleep 1
        waited=$((waited + 1))
    done
    say "the session's state is $(session_state), not $want (after $seconds s): $(session_line)"
    return 1
}

# The app's playback service runs in the foreground (what keeps the process
# - and the music - with the app hidden and the screen off).
service_foreground() {
    adb shell dumpsys activity services "$PACKAGE" </dev/null 2>/dev/null | tr -d '\r' \
        | grep -q "isForeground=true"
}

# The app's lines that say Android refused its playback service (none:
# nothing) - the music would then pause by itself, or before that fix,
# play on into a frozen process.
refusals() {
    app_log | tr -d '\r' | grep -E "playback service could not|the music paused: Android" | tail -n 4
}

# The service, in the foreground, and no refusal in the log ($1: when).
service_kept() {
    local found
    found=$(refusals)
    if [ -n "$found" ]; then
        say "$1: Android refused the playback service"
        printf '%s\n' "$found" | sed 's/^/smoke:   /'
        return 1
    fi
    if ! service_foreground; then
        say "$1: the playback service is not in the foreground"
        app_log | tr -d '\r' | grep -E "playback service" | tail -n 6 | sed 's/^/smoke:   /'
        adb shell dumpsys activity services "$PACKAGE" </dev/null 2>/dev/null | tr -d '\r' \
            | grep -E "ServiceRecord|isForeground|startRequested" | head -n 6 | sed 's/^/smoke:   /'
        return 1
    fi
}

# The seconds into the track the app said last while playing (the debug
# APK logs it every 15 s and at every change).
played() {
    app_log | grep "playing: " | tail -n 1 | sed -n 's/.* playing: \([0-9]*\) s into.*/\1/p'
}

# A media key (the app in the background: it goes to the media session).
media_key() {
    adb shell input keyevent "$1"
    sleep 2
}

# Airplane mode, no Wi-Fi, no mobile data: everything after runs offline.
go_offline() {
    if ! adb shell cmd connectivity airplane-mode enable >/dev/null 2>&1; then
        adb shell settings put global airplane_mode_on 1
        adb shell am broadcast -a android.intent.action.AIRPLANE_MODE --ez state true >/dev/null 2>&1
    fi
    adb shell svc wifi disable >/dev/null 2>&1
    adb shell svc data disable >/dev/null 2>&1
    say "offline: airplane mode $(adb shell settings get global airplane_mode_on | tr -d '\r'), no Wi-Fi, no mobile data"
}

# The app cannot reach the network and did not try: its process is not in
# the inet group (no INTERNET permission: the kernel lets it open no
# network socket), and no socket of its uid is in /proc/net.
no_network() {
    local pid status groups uid sockets
    pid=$(app_pid)
    [ -n "$pid" ] || { say "no network: no process to look at"; return 0; }
    status=$(adb shell cat "/proc/$pid/status" | tr -d '\r')
    groups=$(printf '%s\n' "$status" | sed -n 's/^Groups:[[:space:]]*//p')
    uid=$(printf '%s\n' "$status" | awk '/^Uid:/ { print $2 }')
    case " $groups " in
        *" 3003 "*) say "the app's process is in the inet group: it may open sockets"; return 1 ;;
    esac
    sockets=$(adb shell cat /proc/net/tcp /proc/net/tcp6 /proc/net/udp /proc/net/udp6 2>/dev/null \
        | tr -d '\r' | awk -v u="$uid" '$8 == u' | wc -l)
    [ "${sockets:-0}" -eq 0 ] || { say "the app (uid $uid) has $sockets network sockets"; return 1; }
    say "no network: uid $uid not in the inet group (groups: ${groups:-none}), no network socket"
}

# The controls in portrait and landscape, turned there and back again
# (scripts/ci/controls.sh): in place, inside the safe area, and each tap -
# play/pause, 15 s on and back, the seek bar, next, previous, the list of
# faces and About in it, the folder picker - doing its work.
rotation_controls() {
    say "the controls in portrait and landscape, turned there and back"
    local failed=0
    rm -f "$OUT/layout-report.txt"
    ctl_rotate 0; ctl_check portrait taps || failed=1
    ctl_rotate 1; ctl_check landscape taps || failed=1
    ctl_rotate 0; ctl_check portrait-again || failed=1
    ctl_rotate 1; ctl_check landscape-again || failed=1
    ctl_rotate 0
    [ "$failed" = 0 ] || { say "the controls failed in an orientation: $(tr '\n' ';' < "$OUT/layout-report.txt" | cut -c1-600)"; return 1; }
    healthy "the controls in both orientations" || return 1
    # (the long track playing again for what follows)
    start_activity --esa amp.paths "/sdcard/Android/data/$PACKAGE/files/music/0-long.wav" || return 1
    sleep 3
}

# About: the list of faces opened from the top bar (where its buttons are,
# the app's layout line says), About at the list's top right, the panel
# checked in portrait, its first link tapped - nothing opened before the
# tap, then the browser's business: the app itself still has no socket -,
# turned to landscape with About open, Close, the list checked in
# landscape, About again and Back to the list, turned back to portrait with
# the list open, Back out of it. The music plays on throughout.
about() {
    say "About: from the list of faces, in portrait and landscape, a link, and back"
    local opened backs focus browser
    rm -f "$OUT/layout-report.txt"
    CTL_LABEL=about
    CTL_FAILED=0
    ctl_rotate 0
    ctl_show_controls || { say "the controls do not show"; return 1; }
    ctl_verify faces folder files >/dev/null || return 1
    ctl_tap faces || return 1
    sleep 2
    ctl_verify about >/dev/null || return 1
    app_log | grep "faces list: About at" | tail -n 1
    screenshot about-list
    ctl_tap about || return 1
    sleep 1
    ctl_verify faces folder files close link >/dev/null || return 1
    screenshot about
    healthy "About" || return 1

    ctl_rotate 1
    ctl_verify faces folder files close >/dev/null || { say "About in landscape: $(tail -n 3 "$OUT/layout-report.txt" | tr '\n' ';')"; return 1; }
    screenshot about-landscape
    ctl_tap close || return 1
    sleep 1
    ctl_verify about >/dev/null || { say "the list is not back after Close"; return 1; }
    screenshot about-list-landscape
    ctl_tap about || return 1
    sleep 1
    adb shell input keyevent KEYCODE_BACK
    sleep 2
    ctl_layout | grep -q " close=" && { say "Back did not close About"; return 1; }
    ctl_verify about >/dev/null || { say "Back from About did not return to the list"; return 1; }
    ctl_rotate 0
    ctl_verify about >/dev/null || { say "the list turned to portrait: $(tail -n 3 "$OUT/layout-report.txt" | tr '\n' ';')"; return 1; }
    adb shell input keyevent KEYCODE_BACK
    sleep 2
    ctl_layout | grep -q " about=" && { say "Back did not close the list"; return 1; }

    if [ "${API:-0}" -lt 28 ]; then
        # (left out on Android 8: its emulator's web view shell crashes on the
        # link - is a later death in the background the browser's doing or
        # the app's? Without it, the run tells)
        say "(API $API: About's link step left out - the emulator's web view shell crashes there)"
    else
        # (the link last: what the browser does - a first-run screen, or the
        # emulator's own web view shell crashing on API 26 - is not the app's)
        ctl_show_controls || { say "the controls do not show"; return 1; }
        ctl_verify faces >/dev/null || return 1
        ctl_tap faces || return 1
        sleep 2
        ctl_verify about >/dev/null || return 1
        ctl_tap about || return 1
        sleep 1
        ctl_verify faces folder files close link >/dev/null || return 1
        opened=$(app_log | grep -c "about: opening")
        [ "$opened" = 0 ] || { say "a link was opened before it was tapped"; return 1; }
        ctl_tap link || return 1
        wait_for_line "about: opening https://github.com/c0decave/axross in the browser" 5 \
            || { say "the link did not go to the browser"; return 1; }
        sleep 4
        focus=$(adb shell dumpsys window 2>/dev/null | tr -d '\r' | grep -m1 mCurrentFocus)
        say "after the link: $focus"
        screenshot about-link
        # (the browser stopped and its windows - a first-run screen, or the
        # emulator's web view shell's crash dialog, which stays over the app
        # and takes its taps - closed: what follows is the app's)
        browser=$(printf '%s\n' "$focus" | grep -oE "[a-z][a-z0-9_]*(\.[a-z0-9_]+)+" | grep -v "^io\.github\.c0decave" | head -n 1)
        [ -n "$browser" ] && adb shell am force-stop "$browser" </dev/null >/dev/null 2>&1
        adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS </dev/null >/dev/null 2>&1
        start_activity || return 1
        sleep 2
        no_network || return 1
        healthy "the link" || return 1
        # (a browser may take the audio focus - API 26's web view shell does as
        # it crashes - and losing it pauses the music, as for any other player)
        if [ "$(session_state)" = 2 ]; then
            say "(the browser took the audio focus: paused, played on)"
            media_key KEYCODE_MEDIA_PLAY
            wait_state 3 5 || { say "the play key did not play after the link"; return 1; }
        fi
        # (out of About and the list - as far as they are still open)
        backs=0
        while ctl_layout | grep -q " close=\| about=" && [ "$backs" -lt 3 ]; do
            adb shell input keyevent KEYCODE_BACK
            sleep 2
            backs=$((backs + 1))
        done
    fi
    [ "$(session_state)" = 3 ] || { say "the music stopped on About: $(session_line)"; return 1; }
    adb shell dumpsys activity activities | grep -q "mResumedActivity.*$PACKAGE\|ResumedActivity.*$PACKAGE" \
        || { say "the app is not in front after About and Back"; return 1; }
    healthy "back from About" || return 1
}

# Turned while the music plays and while it is paused (the user's report:
# what happens to the buttons, and to the music, between portrait and
# landscape): the same process, playback not opened again (no new
# "opening" line), the same track, the position going on while playing and
# standing while paused, the state (playing / paused) kept.
# (the newest "opening FILE (..., track N)": the player starting a track)
last_opening() { app_log | grep -E "opening .*, track [0-9]+\)" | tail -n 1; }
rotation_keeps_state() {
    say "turned while playing and while paused: the state kept, nothing started again"
    local pid opened title p0 p1 s0 s1 r started
    pid=$(app_pid)
    wait_state 3 10 || { say "not playing before the turns"; return 1; }
    sleep 16
    opened=$(last_opening)
    title=$(app_log | grep "playing: " | tail -n 1 | sed -n 's/.* s into //p')
    p0=$(played)
    started=$(date +%s)
    for r in 1 0 3 0 1 0; do
        ctl_rotate "$r"
        [ "$(app_pid)" = "$pid" ] || { say "the process changed on the turn to $r"; gone_why; return 1; }
        [ "$(session_state)" = 3 ] || { say "not playing after the turn to $r: $(session_line)"; return 1; }
    done
    # (the debug APK says where it is every 15 s: long enough for one more)
    while [ $(($(date +%s) - started)) -lt 34 ]; do sleep 1; done
    p1=$(played)
    say "playing through 6 turns: ${p0:-?} s -> ${p1:-?} s into ${title:-?}"
    [ "$(last_opening)" = "$opened" ] \
        || { say "playback was opened again on a turn: $(last_opening)"; return 1; }
    [ "$(app_log | grep "playing: " | tail -n 1 | sed -n 's/.* s into //p')" = "$title" ] \
        || { say "another track after the turns"; return 1; }
    [ "${p1:-0}" -ge $(( ${p0:-0} + 15 )) ] || { say "the position did not go on through the turns"; return 1; }

    media_key KEYCODE_MEDIA_PAUSE
    wait_state 2 5 || { say "the pause key did not pause"; return 1; }
    s0=$(session_position)
    for r in 1 0 3 0; do
        ctl_rotate "$r"
        [ "$(app_pid)" = "$pid" ] || { say "the process changed on the turn to $r (paused)"; gone_why; return 1; }
        [ "$(session_state)" = 2 ] || { say "no longer paused after the turn to $r: $(session_line)"; return 1; }
    done
    s1=$(session_position)
    say "paused through 4 turns: ${s0:-?} ms -> ${s1:-?} ms"
    [ -n "$s0" ] && [ -n "$s1" ] && [ $(( s1 - s0 )) -le 1000 ] && [ $(( s0 - s1 )) -le 1000 ] \
        || { say "the position moved while paused"; return 1; }
    [ "$(last_opening)" = "$opened" ] \
        || { say "playback was opened again on a turn while paused"; return 1; }
    media_key KEYCODE_MEDIA_PLAY
    wait_state 3 5 || { say "the play key did not play after the turns"; return 1; }
    healthy "the turns while playing and paused" || return 1
}

# A configuration change no manifest can list: an overlay of the system's
# (what switching the navigation mode is, Android 10+; the display cutout's
# emulation on Android 9). Android makes the activity anew; MainActivity
# .onDestroy saves, and RestartActivity starts the player afresh once the
# old process is gone - when the app was in front.
pick_overlay() {
    local list o
    list=$(adb shell cmd overlay list android </dev/null 2>/dev/null | tr -d '\r')
    for o in com.android.internal.systemui.navbar.threebutton \
        com.android.internal.display.cutout.emulation.corner \
        com.android.internal.display.cutout.emulation.tall; do
        printf '%s\n' "$list" | grep -q " $o\$" || continue
        OVERLAY=$o
        if printf '%s\n' "$list" | grep -q "\[x\] $o\$"; then
            OVERLAY_ON=disable OVERLAY_OFF=enable
        else
            OVERLAY_ON=enable OVERLAY_OFF=disable
        fi
        return 0
    done
    return 1
}

# The app's activity is the one in front.
in_front() {
    adb shell dumpsys activity activities </dev/null 2>/dev/null | tr -d '\r' \
        | grep -E "mResumedActivity|ResumedActivity:" | grep -q "$PACKAGE"
}

# Waits (40 s) until the app runs in another process than $1 with
# "restored:" in its log; RESTARTED: yes, or no when the same process
# still runs (not made anew), or gone.
wait_restart() {
    local old=$1 waited=0 now
    RESTARTED=gone
    while [ "$waited" -lt 40 ]; do
        sleep 1
        waited=$((waited + 1))
        now=$(app_pid)
        if [ -n "$now" ] && [ "$now" != "$old" ] && restored_line "$now" | grep -q .; then
            RESTARTED=yes
            return 0
        fi
    done
    [ "$(app_pid)" = "$old" ] && RESTARTED=no
    return 0
}

# With the app in front and the music playing, the overlay on and off
# again: each time the app is back by itself in a new process, in front,
# the list restored, and the music playing on.
overlay_change() {
    pick_overlay || { say "no overlay to change on this device (API $API): skipped"; return 0; }
    local step old
    for step in "$OVERLAY_ON" "$OVERLAY_OFF"; do
        start_activity || return 1
        sleep 2
        media_key KEYCODE_MEDIA_PLAY
        wait_state 3 10 || { say "not playing before the overlay change"; return 1; }
        old=$(app_pid)
        say "an overlay changed with the app in front and playing ($step $OVERLAY): back by itself, playing on"
        adb logcat -c
        adb shell cmd overlay "$step" "$OVERLAY" </dev/null >/dev/null 2>&1
        wait_restart "$old"
        app_log | grep -E "saved before|made anew|restart:|play on|restored:" | tail -n 6 | sed 's/^/smoke:   /'
        case "$RESTARTED" in
            no) say "(the activity was not made anew: nothing to check)" ;;
            gone)
                say "the app did not come back after the overlay change (process $(app_pid))"
                app_log | grep -E "made anew|restart:|destroyed|starting|ended" | tail -n 8 | sed 's/^/smoke:   /'
                gone_why
                return 1
                ;;
            yes)
                wait_state 3 15 || { say "the music did not play on after the restart"; return 1; }
                in_front || { say "the app is not in front after the restart"; return 1; }
                ;;
        esac
        healthy "the overlay change ($step, in front)" || return 1
    done
}

# With the music playing in the background (the app hidden, another app's
# screen in front), the overlay on: the app must not come to the front.
# Either it plays on (no relaunch in the background), or it ends quietly
# with its state saved (and offers to play on in a notification); a start
# then brings the list back. Then the overlay off again, the app in front.
overlay_background() {
    pick_overlay || { say "no overlay to change on this device (API $API): skipped"; return 0; }
    local old
    start_activity || return 1
    sleep 2
    media_key KEYCODE_MEDIA_PLAY
    wait_state 3 10 || { say "not playing before the overlay change"; return 1; }
    adb shell input keyevent KEYCODE_HOME
    sleep 3
    old=$(app_pid)
    say "an overlay changed with the music playing in the background ($OVERLAY_ON $OVERLAY): the app stays behind"
    adb logcat -c
    adb shell cmd overlay "$OVERLAY_ON" "$OVERLAY" </dev/null >/dev/null 2>&1
    sleep 15
    if in_front; then
        say "the app came to the front by itself over another app"
        return 1
    fi
    app_log | grep -E "saved before|made anew|restart:|play on|destroyed" | tail -n 5 | sed 's/^/smoke:   /'
    if [ "$(app_pid)" = "$old" ]; then
        say "(not made anew in the background: the music plays on, state $(session_state))"
        [ "$(session_state)" = 3 ] || { say "the music stopped in the background: $(session_line)"; return 1; }
        # (Android makes it anew when it comes to the front instead: the
        # restart path then, the music playing on)
        adb logcat -c
        start_activity || return 1
        wait_restart "$old"
        app_log | grep -E "saved before|made anew|restart:|play on" | tail -n 4 | sed 's/^/smoke:   /'
        case "$RESTARTED" in
            yes)
                say "made anew on coming to the front: back by itself, playing on"
                wait_state 3 15 || { say "the music did not play on after the restart"; return 1; }
                ;;
            no) say "(not made anew on coming to the front either: the same process plays on)" ;;
            gone) say "the app did not come back on coming to the front"; gone_why; return 1 ;;
        esac
    else
        if adb shell dumpsys notification --noredact </dev/null 2>/dev/null | grep -q "Music stopped by a system change"; then
            say "ended quietly in the background; the play-on notification is there"
        else
            say "ended quietly in the background (no play-on notification seen)"
        fi
        start_activity || return 1
        wait_restored 30 || { say "nothing restored after the change in the background"; gone_why; return 1; }
        restored_line "$(app_pid)" | sed 's/^/smoke:   /'
    fi
    in_front || { say "the app is not in front after it was started again"; return 1; }
    healthy "the overlay change in the background" || return 1
    # (as it was, the app in front: the restart path once more - after the
    # minute in which at most three restarts are allowed, MainActivity's
    # guard against an overlay applied again and again)
    say "(a minute for the restart guard's window, then the overlay undone)"
    sleep 61
    start_activity || return 1
    sleep 2
    old=$(app_pid)
    adb logcat -c
    adb shell cmd overlay "$OVERLAY_OFF" "$OVERLAY" </dev/null >/dev/null 2>&1
    wait_restart "$old"
    [ "$RESTARTED" != gone ] || { say "the app did not come back after the overlay was undone"; app_log | grep -E "made anew|restart:|too often" | tail -n 4 | sed 's/^/smoke:   /'; gone_why; return 1; }
    healthy "the overlay undone" || return 1
}

start_activity() {
    adb shell am start -W -n "$PACKAGE/$ACTIVITY" "$@" >/dev/null || return 1
}

# The activity shown again after the home screen, a frame drawn.
home_and_back() {
    local before
    before=$(app_log | grep -c -- "frame after resume")
    adb shell input keyevent KEYCODE_HOME
    sleep "$1"
    start_activity || return 1
    local waited=0
    while [ "$(app_log | grep -c -- "frame after resume")" -le "$before" ]; do
        [ "$waited" -lt 60 ] || { say "no frame after the activity was shown again"; return 1; }
        sleep 1
        waited=$((waited + 1))
    done
}

# One run with the renderer $1: auto (the app chooses), gl or vulkan.
run() {
    local backend=$1 pid
    adb shell am force-stop "$PACKAGE" >/dev/null 2>&1
    adb shell setprop debug.axrossamp.backend "$backend"
    adb logcat -c
    say "starting the activity (renderer: $backend)"
    start_activity || return 1

    if ! wait_for_line "first frame" "$FIRST_FRAME_SECONDS"; then
        say "no first frame within $FIRST_FRAME_SECONDS s"
        return 1
    fi
    pid=$(app_pid)
    if [ -z "$pid" ]; then
        say "the process is gone right after its first frame"
        return 1
    fi
    app_log | grep -- "backend:" | tail -1
    app_log | grep -- "renderer:" | tail -1
    app_log | grep -- "first frame" | tail -1
    screenshot "$backend-first"

    say "alive for $ALIVE_SECONDS s?"
    sleep "$ALIVE_SECONDS"
    [ "$(app_pid)" = "$pid" ] || { say "the process died or was started again"; gone_why; return 1; }
    healthy "the start" || return 1

    say "a tap (the controls hide), a swipe (the next face)"
    adb shell input tap 300 600
    adb shell input swipe 600 700 100 700 200
    sleep 3
    [ "$(app_pid)" = "$pid" ] || { say "the process died on a touch"; gone_why; return 1; }
    screenshot "$backend-swiped"

    say "rotation to landscape and back"
    adb shell settings put system accelerometer_rotation 0
    adb shell settings put system user_rotation 1
    sleep 4
    [ "$(app_pid)" = "$pid" ] || { say "the process died on rotation"; gone_why; return 1; }
    screenshot "$backend-landscape"
    adb shell settings put system user_rotation 0
    sleep 3

    say "to the home screen and back (the surface is lost and made anew)"
    home_and_back 4 || return 1
    sleep 3
    [ "$(app_pid)" = "$pid" ] || { say "the process died after it was shown again"; gone_why; return 1; }
    screenshot "$backend-resumed"
    healthy "home and back" || return 1
    return 0
}

# A new list handed over just as the old one ends (CI run 48647501898, API
# 34): the list's end - "stopped" - and the new list's "playing" a moment
# apart. The service used to be ended at the end and then only "shown" as
# it was being destroyed: the music played on without it, Android 14
# refused every later start from the background, and with the screen off
# the process froze. The playback service must stay through it - in the
# foreground, the same one, not ended and not started anew - and the music
# play on with the app hidden and the screen off. Three times: the new list
# handed over as soon as the session says the old one ended, 1 s and 3 s
# after (within the service's 5 s before it ends: ServicePlan).
handover_at_list_end() {
    local dir=$1 delay p1 p2 ended started
    service_kept "before the handover at the list's end" || return 1
    for delay in 0 1 3; do
        say "a list ends, a new one is handed over ${delay} s after: the playback service stays"
        adb logcat -c
        start_activity --esa amp.paths "$dir/1-sine.mp3,$dir/3-sine.flac" || return 1
        wait_for_line "opening 1-sine.mp3 (to play" 15 || { say "the short list was not opened"; return 1; }
        wait_state 1 20 || { say "the short list did not end"; return 1; }
        [ "$delay" = 0 ] || sleep "$delay"
        start_activity --esa amp.paths "$dir/0-long.wav" || return 1
        wait_state 3 10 || { say "the new list does not play"; return 1; }
        # (past the 5 s an end waits: a service ended in between is gone by now)
        sleep 7
        ended=$(app_log | grep -c "the playback service ends")
        started=$(app_log | grep -c "the playback service is there")
        if [ "$ended" != 0 ] || [ "$started" != 0 ]; then
            say "the playback service ended ($ended) or was started anew ($started) in the handover"
            app_log | tr -d '\r' | grep -E "playback service|playing: 0 s|tracks so far" | tail -n 10 | sed 's/^/smoke:   /'
            return 1
        fi
        service_kept "after the handover ${delay} s after the list's end" || return 1
    done
    say "the handed-over list in the background with the screen off, 20 s"
    adb shell input keyevent KEYCODE_HOME
    sleep 3
    p1=$(played)
    adb shell input keyevent KEYCODE_SLEEP
    sleep 20
    wait_state 3 5 || { say "not playing with the screen off after the handover"; return 1; }
    p2=$(played)
    say "after the handover, the screen off: ${p1:-?} s -> ${p2:-?} s into the track"
    [ "${p2:-0}" -gt "${p1:-0}" ] || { say "the position did not go on with the screen off after the handover"; service_kept "the screen off after the handover"; return 1; }
    service_kept "the screen off after the handover" || return 1
    adb shell input keyevent KEYCODE_WAKEUP
    sleep 1
    adb shell input keyevent 82
    healthy "the handover at the list's end" || return 1
}

# A change of the audio focus told to the debug APK (Bridge.testFocus: a
# broadcast only the shell may send): -2 lost for a moment, 1 back.
test_focus() {
    adb shell am broadcast -a io.github.c0decave.axrossamp.debug.TEST_FOCUS -p "$PACKAGE" \
        --ei change "$1" </dev/null >/dev/null 2>&1
}

# A call or an alarm takes the sound for a moment while the app is in the
# background: the music pauses and plays on by itself after it. For that
# the playback service must stay in the foreground through the pause - out
# of it, Android 12+ refuses it the way back from the background, and the
# music stayed paused ("Android did not let the music play on"). First
# told to the app, so that it is checked for certain; then with a call of
# the emulator's own, where its telephony takes the audio focus.
focus_for_a_moment() {
    local waited took before
    say "the sound taken for a moment with the app in the background: paused, then playing on by itself"
    adb shell input keyevent KEYCODE_HOME
    sleep 3
    wait_state 3 10 || { say "not playing before the moment without the focus"; return 1; }
    service_kept "before the moment without the focus" || return 1
    test_focus -2
    wait_state 2 6 || { say "the focus lost for a moment did not pause the music"; return 1; }
    # (longer than the 5 s after which a start from the background is no
    # longer one "just after the app was in front")
    sleep 12
    if ! service_foreground; then
        say "paused for a moment: the playback service left the foreground (Android 12+ does not let it back from the background)"
        return 1
    fi
    test_focus 1
    if ! wait_state 3 8; then
        say "the focus is back: the music does not play on"
        refusals | sed 's/^/smoke:   /'
        return 1
    fi
    sleep 4
    [ "$(session_state)" = 3 ] || { say "the music stopped again after the focus came back: state $(session_state)"; refusals | sed 's/^/smoke:   /'; return 1; }
    service_kept "after the moment without the focus" || return 1
    say "a moment without the focus: paused, the service kept in the foreground, played on"

    # the user's own pause in such a moment stands: nothing plays on
    test_focus -2
    wait_state 2 6 || { say "the focus lost for a moment did not pause the music (second time)"; return 1; }
    media_key KEYCODE_MEDIA_PAUSE
    test_focus 1
    sleep 4
    [ "$(session_state)" = 2 ] || { say "the focus back after the user's own pause: state $(session_state), not paused"; return 1; }
    media_key KEYCODE_MEDIA_PLAY
    wait_state 3 8 || { say "the play key did not play after the user's pause in a moment without the focus"; return 1; }
    service_kept "after the user's pause in a moment without the focus" || return 1

    # a real call (the emulator's console): where its telephony takes the
    # audio focus for the ringing, the same must hold
    say "a call of the emulator's: ringing for 8 s, then gone"
    before=$(app_log | grep -c "audio focus: lost")
    "$ADB_BIN" emu gsm call 5550123 </dev/null >/dev/null 2>&1
    waited=0
    took=""
    while [ "$waited" -lt 12 ]; do
        if [ "$(app_log | grep -c "audio focus: lost")" -gt "$before" ]; then
            took=$(app_log | tr -d '\r' | grep "audio focus: lost" | tail -n 1 | sed 's/.*audio focus: //')
            break
        fi
        sleep 1
        waited=$((waited + 1))
    done
    sleep 8
    "$ADB_BIN" emu gsm cancel 5550123 </dev/null >/dev/null 2>&1
    case "$took" in
        "lost for a moment")
            if ! wait_state 3 15; then
                say "after the call the music does not play on"
                refusals | sed 's/^/smoke:   /'
                return 1
            fi
            service_kept "after the call" || return 1
            say "the call: paused for it, played on after it"
            ;;
        "")
            say "(the emulator's call took no audio focus on API $API: only the told change was checked)"
            ;;
        *)
            # (taken for good: paused like for any other player, by design)
            say "(the emulator's call took the audio focus for good on API $API: the music stays paused; played again)"
            media_key KEYCODE_MEDIA_PLAY
            ;;
    esac
    sleep 2
    adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS </dev/null >/dev/null 2>&1
    [ "$(session_state)" = 3 ] || { media_key KEYCODE_MEDIA_PLAY; wait_state 3 8 || { say "not playing after the call step"; return 1; }; }
    healthy "a moment without the focus" || return 1
}

# The loops, the music, the destroyed activity, the monkey: with the
# renderer that passed.
stress() {
    local pid
    pid=$(app_pid)

    say "rotation loop ($LOOPS times)"
    for i in $(seq 1 "$LOOPS"); do
        adb shell settings put system user_rotation $((i % 4))
        sleep 0.$((RANDOM % 9 + 5))
    done
    adb shell settings put system user_rotation 0
    sleep 3
    [ "$(app_pid)" = "$pid" ] || { say "the process died in the rotation loop"; gone_why; return 1; }
    healthy "the rotation loop" || return 1

    say "pause/resume loop ($LOOPS times, the last one long enough to rest)"
    for i in $(seq 1 "$LOOPS"); do
        home_and_back $((RANDOM % 3 + 1)) || return 1
    done
    home_and_back 8 || return 1
    [ "$(app_pid)" = "$pid" ] || { say "the process died in the pause/resume loop"; gone_why; return 1; }
    healthy "the pause/resume loop" || return 1

    say "music, one of the files still being copied in"
    local dir="/sdcard/Android/data/$PACKAGE/files/music" copier
    adb shell mkdir -p "$dir"
    # (no spaces in the names: the device's shell splits am's arguments;
    # first a track long enough to play on in the background)
    python3 - "$OUT/long.wav" <<'PY'
import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
    w.writeframes(b"".join(struct.pack("<h", int(6000 * math.sin(2 * math.pi * 330 * i / 8000)))
                           for i in range(8000 * 420)))
PY
    adb push "$OUT/long.wav" "$dir/0-long.wav" >/dev/null
    rm -f "$OUT/long.wav"
    adb push "$ROOT/tests/media/sine.mp3" "$dir/1-sine.mp3" >/dev/null
    adb push "$ROOT/tests/media/sine.flac" "$dir/3-sine.flac" >/dev/null
    for f in vbr-noxing-long.mp3 chirp.opus; do
        [ -f "$ROOT/axross-amp/tests/media/$f" ] && adb push "$ROOT/axross-amp/tests/media/$f" "$dir/4-$f" >/dev/null
    done
    # (copied a while ago, as far as their times say)
    adb shell "touch -t 202001010000 $dir/*"
    adb push "$ROOT/tests/media/sine.mp3" "/data/local/tmp/amp-source.mp3" >/dev/null
    # (a copy that goes on for half a minute: a piece a second)
    adb shell "rm -f $dir/2-growing.mp3; for i in \$(seq 1 30); do cat /data/local/tmp/amp-source.mp3 >> $dir/2-growing.mp3; sleep 1; done" &
    copier=$!
    sleep 2
    local paths all
    all=$(adb shell ls "$dir" | tr -d '\r' | sed "s#^#$dir/#")
    # (first the short tracks and the one being copied in: it is passed over)
    paths=$(printf '%s\n' "$all" | grep -v "0-long" | paste -sd, -)
    say "handing over: $paths"
    adb logcat -c
    start_activity --esa amp.paths "$paths" || return 1
    if ! wait_for_line "done in" 20; then
        say "no track opened within 20 s"
        return 1
    fi
    if ! wait_for_line "still being copied" 30; then
        say "the file being copied was not passed over"
        return 1
    fi
    app_log | grep -E "test tracks|done in|still being copied|tracks in the list|output:" | head -n 12
    # (then the long track first, for the background: the others behind it)
    paths=$(printf '%s\n' "$all" | grep -v "growing" | paste -sd, -)
    say "handing over: $paths"
    start_activity --esa amp.paths "$paths" || return 1
    wait_for_line "opening 0-long.wav (to play" 20 || { say "the long track was not opened"; return 1; }
    sleep 5
    [ "$(app_pid)" = "$pid" ] || { say "the process died while playing"; gone_why; return 1; }
    healthy "the music" || return 1
    wait_state 3 20 || { say "not playing"; return 1; }

    say "playing on in the background: home, then 60 s"
    adb shell input keyevent KEYCODE_HOME
    sleep 60
    [ "$(app_pid)" = "$pid" ] || { say "the process is gone in the background"; gone_why; return 1; }
    wait_state 3 5 || { say "not playing after 60 s in the background"; return 1; }
    local p1 p2 p3
    p1=$(played)
    say "60 s in the background: playing, ${p1:-?} s into the track"
    [ "${p1:-0}" -ge 45 ] || { say "the position did not go on in the background"; return 1; }
    service_kept "60 s in the background" || return 1
    healthy "60 s in the background" || return 1

    say "the screen off, 20 s"
    adb shell input keyevent KEYCODE_SLEEP
    sleep 20
    [ "$(app_pid)" = "$pid" ] || { say "the process is gone with the screen off"; gone_why; return 1; }
    wait_state 3 5 || { say "not playing with the screen off"; return 1; }
    p2=$(played)
    say "the screen off: playing, ${p2:-?} s into the track"
    [ "${p2:-0}" -gt "${p1:-0}" ] || { say "the position did not go on with the screen off"; service_kept "the screen off"; return 1; }
    service_kept "the screen off" || return 1
    adb shell input keyevent KEYCODE_WAKEUP
    sleep 1
    adb shell input keyevent 82
    healthy "the screen off" || return 1

    handover_at_list_end "$dir" || return 1
    focus_for_a_moment || return 1
    [ "$(app_pid)" = "$pid" ] || { say "the process changed in the handover at the list's end"; gone_why; return 1; }

    say "media keys, the app in the background"
    adb shell input keyevent KEYCODE_HOME
    sleep 2
    media_key KEYCODE_MEDIA_PAUSE
    wait_state 2 5 || { say "the pause key did not pause"; return 1; }
    media_key KEYCODE_MEDIA_PLAY
    wait_state 3 5 || { say "the play key did not play"; return 1; }
    p1=$(session_position)
    media_key KEYCODE_MEDIA_FAST_FORWARD
    p2=$(session_position)
    say "fast forward: ${p1:-?} ms -> ${p2:-?} ms"
    [ "${p2:-0}" -ge $(( ${p1:-0} + 10000 )) ] || { say "fast forward did not go on 15 s"; app_log | grep "media:" | tail -n 3; return 1; }
    media_key KEYCODE_MEDIA_REWIND
    p3=$(session_position)
    say "rewind: ${p2:-?} ms -> ${p3:-?} ms"
    [ "${p3:-0}" -le $(( ${p2:-0} - 10000 )) ] || { say "rewind did not go back 15 s"; return 1; }
    media_key KEYCODE_MEDIA_PLAY_PAUSE
    wait_state 2 5 || { say "play/pause did not pause"; return 1; }
    media_key KEYCODE_MEDIA_PLAY_PAUSE
    wait_state 3 5 || { say "play/pause did not play"; return 1; }
    media_key KEYCODE_MEDIA_NEXT
    wait_for_line "media: next" 5 || { say "next did not arrive"; return 1; }
    media_key KEYCODE_MEDIA_PREVIOUS
    wait_for_line "media: previous" 5 || { say "previous did not arrive"; return 1; }
    app_log | grep -E "media: |opening .* to play" | tail -n 12
    [ "$(app_pid)" = "$pid" ] || { say "the process died on a media key"; gone_why; return 1; }
    healthy "the media keys" || return 1
    no_network || return 1

    # (next and previous left the short tracks playing, over by now: the
    # long one again, paused, then the play key with the app on screen)
    say "media keys, the app on screen"
    adb logcat -c
    start_activity --esa amp.paths "$dir/0-long.wav" || return 1
    wait_for_line "opening 0-long.wav (to play" 15 || { say "the long track was not opened again"; return 1; }
    sleep 2
    media_key KEYCODE_MEDIA_PAUSE
    wait_state 2 5 || { say "the pause key did not pause with the app on screen"; return 1; }
    media_key KEYCODE_MEDIA_PLAY
    wait_state 3 5 || { say "the play key did not play with the app on screen"; return 1; }
    healthy "the media keys on screen" || return 1

    say "the system's folder picker opened for 10 s, then cancelled: the music plays on"
    local before after
    before=$(played)
    adb shell am start -a android.intent.action.OPEN_DOCUMENT_TREE >/dev/null 2>&1
    sleep 10
    [ "$(session_state)" = 3 ] || { say "the music stopped while the picker was open"; return 1; }
    adb shell input keyevent KEYCODE_BACK
    sleep 2
    start_activity || return 1
    sleep 14
    after=$(played)
    say "the picker: ${before:-?} s -> ${after:-?} s, the session's state $(session_state)"
    [ "$(session_state)" = 3 ] || { say "not playing after the picker was cancelled"; return 1; }
    [ "${after:-0}" -ge $(( ${before:-0} + 10 )) ] || { say "the position did not go on while the picker was open"; return 1; }
    healthy "the picker cancelled" || return 1

    say "a new choice that cannot be played: the old track plays on"
    local title
    title=$(app_log | grep "playing: " | tail -n 1 | sed -n 's/.* s into //p')
    start_activity --esa amp.paths "$dir/no-such-file.mp3" || return 1
    wait_for_line "could not be played\|cannot be opened" 15 || true
    sleep 3
    [ "$(session_state)" = 3 ] || { say "the music stopped for a choice that could not be played"; return 1; }
    say "still playing: $(app_log | grep "playing: " | tail -n 1 | sed -n 's/.* s into //p') (was $title)"
    healthy "a choice that could not be played" || return 1

    say "a new choice: the old track plays until the new one starts"
    start_activity --esa amp.paths "$dir/1-sine.mp3,$dir/3-sine.flac" || return 1
    wait_for_line "opening 1-sine.mp3 (to play" 15 || { say "the new choice was not opened"; return 1; }
    sleep 2
    [ -n "$(app_pid)" ] || { say "the process died on a new choice"; gone_why; return 1; }
    healthy "a new choice" || return 1
    # (the long track again for the rest)
    start_activity --esa amp.paths "$dir/0-long.wav" || return 1
    wait_for_line "opening 0-long.wav (to play" 15 || true
    about || return 1
    rotation_controls || return 1
    rotation_keeps_state || return 1
    seek_to_end || return 1
    adb shell input keyevent KEYCODE_HOME
    sleep 1

    say "playing on in the background, 300 s in all"
    media_key KEYCODE_MEDIA_PLAY
    sleep 220
    [ "$(app_pid)" = "$pid" ] || { say "the process is gone after 300 s in the background"; gone_why; return 1; }
    say "after 300 s: the session's state $(session_state)"
    healthy "300 s in the background" || return 1
    kill "$copier" 2>/dev/null
    wait "$copier" 2>/dev/null
    start_activity || return 1
    sleep 3
    healthy "back after 300 s" || return 1

    say "restart: the state comes back without a pick"
    media_key KEYCODE_MEDIA_PAUSE
    sleep 2
    adb shell am force-stop "$PACKAGE"
    sleep 2
    start_activity || return 1
    if ! wait_restored 30; then
        say "nothing restored after a force-stop"
        return 1
    fi
    restored_line "$(app_pid)"
    pid=$(app_pid)
    say "restart after the process was killed"
    # (the system may start it again by itself: its "restored:" counts -
    # the log is not cleared in between, the process told by its pid)
    adb shell run-as "$PACKAGE" kill -9 "$pid" 2>/dev/null || adb shell am force-stop "$PACKAGE"
    sleep 3
    start_activity || return 1
    if ! wait_restored 30 || [ "$(app_pid)" = "$pid" ]; then
        say "nothing restored after the process was killed (process before $pid, now $(app_pid))"
        return 1
    fi
    restored_line "$(app_pid)"
    pid=$(app_pid)
    healthy "the restarts" || return 1

    overlay_change || return 1
    overlay_background || return 1
    pid=$(app_pid)

    if [ "${API:-0}" -ge 31 ]; then
        say "bold text on and off (no new activity: the same process)"
        adb shell settings put secure font_weight_adjustment 300
        sleep 3
        adb shell settings put secure font_weight_adjustment 0
        sleep 3
        [ "$(app_pid)" = "$pid" ] || { say "the process changed on bold text"; gone_why; return 1; }
        healthy "bold text" || return 1
    fi

    say "the activity destroyed (started anew with CLEAR_TASK): its process ends, a new one starts"
    local old=$pid waited=0
    adb logcat -c
    # (FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_CLEAR_TASK: the running
    # activity is finished - onDestroy - and a new one started)
    adb shell am start -W -f 0x10008000 -n "$PACKAGE/$ACTIVITY" >/dev/null
    while [ "$(app_pid)" = "$old" ]; do
        [ "$waited" -lt 20 ] || { say "the process lives on after its activity was destroyed"; return 1; }
        sleep 1
        waited=$((waited + 1))
    done
    if ! wait_for_line "first frame" 60; then
        say "no first frame after the activity was destroyed"
        start_activity
        wait_for_line "first frame" 30 || return 1
        say "(a first frame only after one more start)"
    fi
    adb logcat -d -s axrossamp:V | grep -E "destroyed|starting" | tail -n 3
    pid=$(app_pid)
    healthy "the destroyed activity" || return 1

    no_network || return 1

    # (first the seed under which the process died in release run
    # 47399954659 on API 34, then a new one)
    monkey_run 10751 || return 1
    monkey_run "$SEED" || return 1
    return 0
}

# A monkey with seed $1 over the app. The process must live through it -
# or, if it ended, that must be the app's own logged restart (made anew by
# a change no manifest can list, back in a new process within 20 s); any
# other end is a death, told with its cause (died_why).
monkey_run() {
    local seed=$1 pid_before log="$OUT/monkey-$1.txt" waited=0
    pid_before=$(app_pid)
    say "monkey: $MONKEY_EVENTS events, seed $seed"
    # (every buffer, the event log too: what is read after is this run's)
    adb logcat -b main -b system -b crash -b events -c 2>/dev/null || adb logcat -c
    adb shell monkey -v -v -p "$PACKAGE" --pct-syskeys 0 --pct-appswitch 0 --throttle 50 -s "$seed" "$MONKEY_EVENTS" > "$log" 2>&1
    sleep 3
    if [ -n "$(app_pid)" ] && [ "$(app_pid)" = "$pid_before" ]; then
        healthy "the monkey (seed $seed)" || { died_why "$log"; return 1; }
        return 0
    fi
    if app_log | grep -q "made anew (a change no manifest can list) while shown: started afresh"; then
        while [ -z "$(app_pid)" ] && [ "$waited" -lt 20 ]; do sleep 1; waited=$((waited + 1)); done
        if [ -n "$(app_pid)" ]; then
            say "(the monkey made the activity anew: the app restarted itself - its own logged restart, back in process $(app_pid))"
            app_log | grep -E "made anew|restart:|restored:" | tail -n 4 | sed 's/^/smoke:   /'
            healthy "the monkey (seed $seed)" || { died_why "$log"; return 1; }
            return 0
        fi
    fi
    # The user's way to end the app: its task removed from the recent apps
    # (the monkey's random keys reach HOME and APP_SWITCH, its touches the
    # launcher's overview) - the activity goes with its task and the
    # process with the activity, as documented. Told apart from a death
    # only by the system's own record of it (wm_destroy_activity,
    # "finish-imm:remove-task", and the task removed), with no crash of the
    # app's in the crash buffer - and the app must start again, its list
    # restored, healthy.
    local removed
    removed=$(adb logcat -d -b events 2>/dev/null | tr -d '\r' \
        | grep -E "wm_destroy_activity: .*$PACKAGE/[^,]*MainActivity,finish-imm:remove-task" | tail -n 1)
    if [ -n "$removed" ] && ! adb logcat -d -b crash 2>/dev/null | grep -q "$PACKAGE"; then
        say "(the monkey removed the app's task from the recent apps - the user's way to end it: the app ended with its task, as it should)"
        printf '%s\n' "$removed" | sed 's/^/smoke:   events: /'
        adb logcat -d -b events 2>/dev/null | tr -d '\r' | grep -E "wm_task_removed: .*$PACKAGE" | tail -n 1 | sed 's/^/smoke:   events: /'
        # (the monkey may have started the app again already - its own
        # MAIN intent: then this start only reaches the running activity,
        # and the new process's "restored:" is in the log from before)
        start_activity || return 1
        if ! wait_restored 30 || [ "$(app_pid)" = "$pid_before" ]; then
            say "not restored after the task was removed (process before ${pid_before:-none}, now $(app_pid))"
            died_why "$log"
            return 1
        fi
        restored_line "$(app_pid)" | sed 's/^/smoke:   /'
        healthy "after the monkey (seed $seed) removed the task" || { died_why "$log"; return 1; }
        return 0
    fi
    local pid_after
    pid_after=$(app_pid)
    say "the process died under the monkey (seed $seed; process before ${pid_before:-none}, after ${pid_after:-none})"
    died_why "$log"
    return 1
}

# Paused long enough for the output to be let go (5 s), the seek bar's
# very end tapped, then play: the output opens again and the stream ends
# at once - the list's end (what the monkey did, seed 10751, just before
# the process died in release run 47399954659). The process must live on.
seek_to_end() {
    say "paused (the output let go), seeked to the very end, then play: the list ends, the app lives on"
    local pid
    pid=$(app_pid)
    adb logcat -c
    media_key KEYCODE_MEDIA_PAUSE
    wait_state 2 5 || { say "not paused"; return 1; }
    sleep 7
    CTL_LABEL=seek-end
    CTL_FAILED=0
    ctl_show_controls || { say "the controls do not show"; return 1; }
    ctl_verify seek >/dev/null || return 1
    # shellcheck disable=SC2046
    ctl_tap seek $(ctl_where seek100) seek || return 1
    app_log | grep "tap: seek" | tail -n 1 | sed 's/^/smoke:   /'
    media_key KEYCODE_MEDIA_PLAY
    sleep 8
    if [ "$(app_pid)" != "$pid" ]; then
        say "the process died at the end of the list (process before $pid, after $(app_pid))"
        died_why
        return 1
    fi
    say "the list ended, the process lives on (state $(session_state))"
    healthy "the end of the list after a seek to the end" || { died_why; return 1; }
    # (the long track again for what follows)
    start_activity --esa amp.paths "/sdcard/Android/data/$PACKAGE/files/music/0-long.wav" || return 1
    sleep 3
}

timeout 300 "$ADB_BIN" wait-for-device || { say "no device"; exit 1; }
say "API $API"
# (a larger log: the steps read the app's lines back, and the system's own
# would push them out of the default 256 KiB)
adb logcat -G 8M >/dev/null 2>&1 || true
say "installing $APK"
# (an install takes longer than other calls on an emulator just booted:
# its own time limit, and once more if the first did not end)
installed=0
for try in 1 2; do
    if timeout --kill-after=10 300 "$ADB_BIN" install -r "$APK"; then
        installed=1
        break
    fi
    say "the install did not end (try $try)"
    sleep 20
done
[ "$installed" = 1 ] || { say "the APK could not be installed"; exit 1; }
# (Android 13+: the notification permission granted beforehand - its
# question would come up over the app at the first play)
if [ "${API:-0}" -ge 33 ]; then
    adb shell pm grant "$PACKAGE" android.permission.POST_NOTIFICATIONS
fi
if adb shell dumpsys package "$PACKAGE" | tr -d '\r' | grep -q "android.permission.INTERNET"; then
    say "the app holds a network permission"
    exit 1
fi
go_offline

result=1
if run auto; then
    say "PASS with the renderer the app chose"
    result=0
else
    adb logcat -d > "$OUT/logcat-auto.txt" 2>/dev/null
    say "retrying with OpenGL ES forced"
    if run gl; then
        echo "::warning title=smoke test::the app reached no first frame with its own choice of renderer on this emulator; it did with OpenGL ES forced (see logcat-auto.txt in the artifact)"
        say "PASS with OpenGL ES forced only"
        result=0
    else
        say "FAIL with either renderer"
    fi
fi
if [ "$result" -eq 0 ]; then
    if stress; then
        say "PASS: the loops, the music, the destroyed activity, the monkey"
    else
        say "FAIL in the stress steps"
        result=1
    fi
fi

adb logcat -d > "$OUT/logcat.txt" 2>/dev/null
app_log > "$OUT/app-log.txt"
say "the app's own lines:"
tail -n 80 "$OUT/app-log.txt"
adb shell am force-stop "$PACKAGE" >/dev/null 2>&1
exit "$result"
