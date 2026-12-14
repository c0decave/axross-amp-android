#!/usr/bin/env bash
# The emulator's smoke test in CI (ci.yml, job smoke):
#
#   scripts/ci/emulator.sh settings API   the emulator for that API level, as
#                                         step outputs for the emulator action
#                                         (arch, target, cores, ram-size,
#                                         disk-size, boot-timeout, build,
#                                         options)
#   scripts/ci/emulator.sh smoke APK OUT  scripts/smoke_test.sh, with what it
#                                         found as annotations of the job
#                                         (the renderer, the first frame, and
#                                         on a failure the log's telling lines)
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"
. scripts/ci/lib.sh

settings() {
    local api=${1:?the API level}
    local arch=x86_64 target=default cores=3 ram=3072M disk=6000M timeout=900 build=""
    # SwiftShader: the emulator's GPU in software, OpenGL ES 3 and Vulkan
    # (where the image offers it), the same on every runner. With its sound
    # device (no -noaudio): the smoke test plays music.
    local options="-no-window -gpu swiftshader_indirect -no-boot-anim -no-snapshot -camera-back none -camera-front none"
    case "$api" in
        26 | 28) ram=2048M ;;
        # (Android 15 and 16: the images come with Google's APIs - a plain
        # one is not offered for x86_64 there)
        35 | 36) target=google_apis ;;
    esac
    {
        echo "arch=$arch"
        echo "target=$target"
        echo "cores=$cores"
        echo "ram-size=$ram"
        echo "disk-size=$disk"
        echo "boot-timeout=$timeout"
        echo "build=$build"
        echo "options=$options"
    } | tee -a "${GITHUB_OUTPUT:-/dev/null}"
}

smoke() {
    local apk=${1:?the APK} out=${2:-smoke-output} rc=0 api
    api=$(timeout 60 adb shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r' || true)
    # (a watchdog under the job's own limit: what was found is still told)
    timeout --kill-after=30 2700 bash scripts/smoke_test.sh "$apk" "$out" 2>&1 \
        | tee "$CI_LOGS/smoke.log" || rc=$?
    [ "$rc" -ne 124 ] || echo "smoke: FAIL - the smoke test did not end within 45 minutes" | tee -a "$CI_LOGS/smoke.log"
    set +e
    {
        echo "API $api, $(timeout 60 adb shell getprop ro.product.cpu.abi 2>/dev/null | tr -d '\r')"
        grep -E 'smoke: PASS|smoke: FAIL|::warning' "$CI_LOGS/smoke.log" | sed 's/^::warning[^:]*:://'
        grep -h -E 'starting|backend:|renderer:|first frame|frame after resume|panic' "$out/app-log.txt" 2>/dev/null | head -n 20
    } | annotate "$([ "$rc" -eq 0 ] && echo notice || echo error)" "Smoke test on API $api"
    # (what the rotation, About and overlay steps found: told on success too)
    grep "^smoke:" "$CI_LOGS/smoke.log" \
        | grep -E "About|after the link|link step|controls \(|turned|playing through|paused through|overlay|made anew|saved before|restart|play on|quietly|stays behind|layout problem|events:|lmk:|monkey|seek|the list ended|died|removed the app|list.s end|after the handover|restored|the focus|the call|emulator.s call" \
        | head -n 60 | annotate notice "The rotation and About steps (API $api)"
    if [ "$rc" -ne 0 ]; then
        tail -n 70 "$out/app-log.txt" 2>/dev/null | annotate error "The app's own log (API $api)"
        cat "$out"/logcat*.txt 2>/dev/null \
            | grep -E 'AndroidRuntime|FATAL|DEBUG +:|libc +:|linker|UnsatisfiedLink|dlopen|NativeActivity|axross|wgpu|RustPanic|Vulkan|EGL|ActivityManager: (Start proc|Process|Force)|ActivityTaskManager: (START|Displayed)' \
            | head -n 90 | annotate error "logcat, the telling lines (API $api)"
        tail -n 40 "$CI_LOGS/smoke.log" | annotate error "The smoke test's own output (API $api)"
        # (why the process died: the crash buffer, the log's fatal signals
        # and kills, the event log, the monkey's own last lines)
        grep -E "^smoke:   (crash|log|events|lmk|monkey|recents): " "$CI_LOGS/smoke.log" | head -n 120 \
            | annotate error "Why the process died (API $api)"
        # (what a health check found - before the app's lines the tail shows)
        grep -A16 "the log says\|the crash log says" "$CI_LOGS/smoke.log" | head -n 40 \
            | annotate error "What the health check found (API $api)"
        # (its steps alone: the app's lines it quotes hide the failing one)
        grep "^smoke:" "$CI_LOGS/smoke.log" | tail -n 30 | annotate error "The smoke test's steps (API $api)"
    fi
    set -e
    return "$rc"
}

case "${1:-}" in
    settings) shift; settings "$@" ;;
    smoke) shift; smoke "$@" ;;
    *) echo "usage: $0 settings API | smoke APK [OUT]" >&2; exit 2 ;;
esac
