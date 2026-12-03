#!/usr/bin/env bash
# The CI's debug APK (ci.yml, job apk), after scripts/ci/android-toolchain.sh:
#
#   1. the Rust side type-checks for Android without a warning (clippy);
#   2. Gradle builds the debug APK (it runs cargo-ndk for arm64-v8a and
#      x86_64 itself), and the APK holds both libraries;
#   3. while android/gradle/verification-metadata.xml is not committed,
#      Gradle writes the file it would be (offered as an artifact to review;
#      docs/ARCHITECTURE.md, "Supply chain").
#
# A failing step leaves the reason as an annotation of the job
# (scripts/ci/lib.sh).
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"
. scripts/ci/lib.sh

APK=android/app/build/outputs/apk/debug/app-debug.apk

clippy() {
    cargo ndk --target arm64-v8a --platform 26 clippy --locked --lib -- -D warnings
}

inspect() {
    ls -l "$APK"
    unzip -l "$APK" | grep -E 'lib/|classes|AndroidManifest|assets/'
    unzip -l "$APK" | grep -q 'lib/arm64-v8a/libaxrossamp.so'
    unzip -l "$APK" | grep -q 'lib/x86_64/libaxrossamp.so'
    sha256sum "$APK"
}

# No network code in the app: no HTTP client, no TLS, no socket library in
# what is compiled for Android (the desktop crate leaves its internet radio
# and its update out there).
offline_crates() {
    local found
    found=$(cargo tree --locked --target aarch64-linux-android -e normal --prefix none \
        | sed 's/ (.*//; s/ v[0-9].*//' | sort -u \
        | grep -E -x 'ureq|reqwest|hyper|hyper-.*|h2|h3|quinn.*|rustls|rustls-.*|webpki.*|native-tls|openssl|openssl-sys|curl|curl-sys|isahc|surf|attohttpc|tungstenite|tokio-tungstenite|socket2|tokio|async-std|http|httparse|url' || true)
    if [ -n "$found" ]; then
        echo "network crates in the Android build:"
        echo "$found"
        return 1
    fi
    echo "no network crate in the Android build"
}

step "No network code in the Android build (cargo tree)" offline_crates
step "The Rust side for Android (clippy, no warnings)" clippy
step "Debug APK (arm64-v8a and x86_64)" gradle_retrying -p android assembleDebug
step "What is in the APK" inspect
# (the release's signature check, rehearsed on the debug APK)
step "The APK's signature (scripts/ci/verify-apk.sh)" bash scripts/ci/verify-apk.sh "$APK" "" arm64-v8a x86_64
{
    echo "$(basename "$APK"): $(stat -c %s "$APK") bytes, sha256 $(sha256sum "$APK" | cut -d' ' -f1)"
    unzip -l "$APK" | grep -E 'lib/.*\.so' || true
} | annotate notice "The debug APK"

# (the release APK built twice from clean clones in different folders, Cargo
# homes and NDK paths, as F-Droid builds it: byte for byte the same, or CI
# fails - proven first in run 46031179547)
bash scripts/ci/reproducible.sh twice

# Gradle's dependency checksums: once android/gradle/verification-metadata.xml
# is committed, Gradle checks every artefact it resolves against it (and
# fails on one it does not list). Without it, the file it would be is
# written here - SHA-1 as well as SHA-256, so the entries can be compared
# with the checksum files Maven repositories publish - over a debug and a
# release build (a release also resolves lint's artefacts), to be reviewed
# and committed (the screenshots job puts it on the branch "screenshots").
if [ ! -f android/gradle/verification-metadata.xml ]; then
    step "Gradle's dependency checksums (to review and commit)" \
        gradle_retrying -p android -PskipCargo --write-verification-metadata sha1,sha256 assembleDebug assembleRelease
fi
