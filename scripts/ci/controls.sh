# The controls in both orientations, checked and tapped (sourced by
# scripts/smoke_test.sh and scripts/ci/screenshots.sh; the debug APK, which
# logs its layout and every control's action - src/screen.rs, log_layout
# and tapped).
#
# The caller has: adb (a function or the tool), PACKAGE, OUT (screenshots go
# there), say. With session_state and session_position (smoke_test.sh) the
# taps are also checked against the media session; without, against the
# app's log only.
#
#   ctl_rotate 0|1|2|3              the screen turned (0 portrait, 1 landscape)
#   ctl_check LABEL [taps]          the controls there, inside the safe area,
#                                   48 dp, not overlapping; a screenshot
#                                   rot-LABEL.png; with "taps": every control
#                                   tapped, its action checked
#
# A problem: said, written to $OUT/layout-report.txt, and ctl_check returns 1.

CTL_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

# (threadtime: every line has its time to the millisecond, so the newest
# "tap: X" line tells a new tap from an old one even when logcat's ring
# buffer has dropped older lines in between - a count would not)
ctl_log() { adb logcat -d -v threadtime -s axrossamp:V 2>/dev/null | tr -d '\r'; }
ctl_layout() { ctl_log | grep "layout: screen" | tail -n 1 | sed 's/.*layout: /layout: /'; }
ctl_last() { ctl_log | grep -F -- "tap: $1" | tail -n 1; }
# (adb shell passes its stdin on to the device: every adb shell here reads
# /dev/null - in a pipeline it swallowed the layout line meant for the check)
ctl_density() { adb shell wm density </dev/null | tr -d '\r' | sed -n 's/.*: \([0-9]*\)$/\1/p' | tail -1; }
ctl_problem() {
    # (on stderr: callers send ctl_verify's coordinates to /dev/null, never
    # the reason it failed)
    say "layout problem ($CTL_LABEL): $*" >&2
    echo "$CTL_LABEL: $*" >> "$OUT/layout-report.txt"
    CTL_FAILED=1
}

ctl_rotate() {
    adb shell settings put system accelerometer_rotation 0 </dev/null >/dev/null 2>&1
    adb shell settings put system user_rotation "$1" </dev/null >/dev/null 2>&1
    adb shell wm user-rotation lock "$1" </dev/null >/dev/null 2>&1 || true
    sleep 4
}

# The centre of control $1 in the layout now (checked: "name x y").
ctl_where() { echo "$CTL_COORDS" | awk -v n="$1" '$1 == n { print $2, $3 }'; }

# Checks the layout now for the controls named; CTL_COORDS: their centres.
ctl_verify() {
    local out rc=0 density
    density=$(ctl_density)
    out=$(ctl_layout | python3 -I "$CTL_ROOT/scripts/ci/layout_check.py" "$density" "$@" 2>"$OUT/.layout-errors") || rc=$?
    CTL_COORDS=$out
    if [ "$rc" -ne 0 ]; then
        while read -r reason; do ctl_problem "$reason"; done < "$OUT/.layout-errors"
        ctl_problem "the layout line: $(ctl_layout | cut -c1-400)"
    fi
    rm -f "$OUT/.layout-errors"
    return "$rc"
}

# The bottom panel shown (a tap on the picture shows or hides it).
ctl_show_controls() {
    local size w h tries=0
    size=$(adb shell wm size </dev/null | tr -d '\r' | sed -n 's/.*: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1)
    read -r w h <<< "$size"
    while [ "$tries" -lt 3 ]; do
        ctl_layout | grep -q " play=" && return 0
        # (the screen as it is turned: wm size is the natural one)
        if [ "$(adb shell settings get system user_rotation </dev/null | tr -d '\r')" = 1 ] || [ "$(adb shell settings get system user_rotation </dev/null | tr -d '\r')" = 3 ]; then
            adb shell input tap $((h / 2)) $((w / 2)) </dev/null
        else
            adb shell input tap $((w / 2)) $((h / 2)) </dev/null
        fi
        sleep 2
        tries=$((tries + 1))
    done
    ctl_layout | grep -q " play="
}

# Taps control $1 (or the point "$2 $3") and waits for "tap: $4" (default $1).
ctl_tap() {
    local name=$1 at expect=${4:-$1} before after waited try screen_before
    for try in 1 2; do
        at=${2:+$2 $3}
        [ -n "$at" ] || at=$(ctl_where "$name")
        [ -n "$at" ] || { ctl_problem "$name: nowhere to tap"; return 1; }
        before=$(ctl_last "$expect")
        screen_before=$(ctl_log | grep "layout: screen" | tail -n 1)
        # shellcheck disable=SC2086
        adb shell input tap $at </dev/null
        waited=0
        while [ "$waited" -lt 6 ]; do
            sleep 1
            after=$(ctl_last "$expect")
            [ -n "$after" ] && [ "$after" != "$before" ] && return 0
            waited=$((waited + 1))
        done
        # (the screen changed under the tap - the controls leave by
        # themselves after 6 s of music without a touch, and a tap on the
        # picture brings them back: once more, with them shown)
        # (not for About, Close or the link: over the list, where a tap on
        # the picture would close it)
        if [ "$try" = 1 ] && [ "$name" != about ] && [ "$name" != close ] && [ "$name" != link ] \
            && [ "$(ctl_log | grep "layout: screen" | tail -n 1)" != "$screen_before" ]; then
            say "($name: the controls had changed under the tap - once more)"
            ctl_show_controls && ctl_verify "$name" >/dev/null || break
            continue
        fi
        break
    done
    ctl_problem "$name: a tap at $at did nothing (no \"tap: $expect\")"
    return 1
}

ctl_state() { type session_state >/dev/null 2>&1 && session_state; }
ctl_position() { type session_position >/dev/null 2>&1 && session_position; }

ctl_check() {
    CTL_LABEL=$1
    CTL_FAILED=0
    local taps=${2:-} p1 p2 s1 s2
    sleep 2
    ctl_show_controls || ctl_problem "the controls do not show"
    ctl_verify faces folder files seek previous back play on next
    adb exec-out screencap -p > "$OUT/rot-$CTL_LABEL.png" 2>/dev/null || true
    if [ "$taps" = taps ] && [ "$CTL_FAILED" = 0 ]; then
        # play/pause, twice: the session follows
        s1=$(ctl_state)
        ctl_tap play && sleep 1
        s2=$(ctl_state)
        if [ -n "$s1" ] && [ "$s1" = "$s2" ]; then ctl_problem "play: the session stayed in state $s1"; fi
        ctl_show_controls; ctl_verify play >/dev/null; ctl_tap play && sleep 1
        # 15 s on and back: the position follows
        ctl_show_controls; ctl_verify on back seek previous next >/dev/null
        p1=$(ctl_position)
        ctl_tap on && sleep 1
        p2=$(ctl_position)
        if [ -n "$p1" ] && [ -n "$p2" ] && [ "$p2" -lt $((p1 + 10000)) ]; then
            ctl_problem "on: the position went from $p1 to $p2 ms"
        fi
        ctl_show_controls; ctl_verify on back seek previous next >/dev/null
        ctl_tap back
        ctl_show_controls; ctl_verify on back seek previous next >/dev/null
        # shellcheck disable=SC2046
        ctl_tap seek $(ctl_where seek25) seek
        ctl_show_controls; ctl_verify on back seek previous next >/dev/null
        ctl_tap next
        ctl_show_controls; ctl_verify on back seek previous next >/dev/null
        ctl_tap previous
        # the list of faces and About in it, and back
        ctl_show_controls; ctl_verify faces folder files >/dev/null
        if ctl_tap faces; then
            sleep 2
            if ctl_verify about >/dev/null; then
                adb exec-out screencap -p > "$OUT/rot-$CTL_LABEL-list.png" 2>/dev/null || true
                if ctl_tap about; then
                    sleep 1
                    # (the panel: its Close inside the safe area, clear of the top bar)
                    ctl_verify faces folder files close >/dev/null
                    adb exec-out screencap -p > "$OUT/rot-$CTL_LABEL-about.png" 2>/dev/null || true
                    adb shell input keyevent KEYCODE_BACK </dev/null
                    sleep 1
                fi
            fi
            adb shell input keyevent KEYCODE_BACK </dev/null
            sleep 2
        fi
        # the folder picker, and back
        ctl_show_controls; ctl_verify faces folder files >/dev/null
        if ctl_tap folder; then
            sleep 3
            adb shell dumpsys window </dev/null 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp" | grep -q -i documentsui \
                || ctl_problem "folder: no picker in front"
            adb shell input keyevent KEYCODE_BACK </dev/null
            sleep 3
            adb shell dumpsys window </dev/null 2>/dev/null | grep -E "mCurrentFocus" | grep -q "$PACKAGE" \
                || ctl_problem "the app is not back in front after the picker"
        fi
    fi
    if [ "$CTL_FAILED" = 0 ]; then
        say "controls ($CTL_LABEL): in place${taps:+, each tap did its work}"
        echo "$CTL_LABEL: ok" >> "$OUT/layout-report.txt"
        return 0
    fi
    return 1
}
