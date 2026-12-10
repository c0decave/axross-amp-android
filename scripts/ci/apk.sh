#!/usr/bin/env bash
# The CI's debug APK (ci.yml, job apk), after scripts/ci/android-toolchain.sh:
#
#   1. the Rust side type-checks for Android without a warning (clippy);
#   2. Gradle builds the debug APK (it runs cargo-ndk for arm64-v8a and
#      x86_64 itself), and the APK holds both libraries;
#   3. Gradle's dependencies are verified against the committed
#      android/gradle/verification-metadata.xml - a build without it fails
#      (fail closed); AMP_WRITE_VERIFICATION=1 has Gradle write it anew, to
#      be reviewed (docs/ARCHITECTURE.md, "Supply chain");
#   4. the build as F-Droid's recipe makes it (its prebuild: no mirror of
#      Maven Central), with that verification on;
#   5. the Gradle wrapper's distribution checksum is services.gradle.org's;
#   6. the Java side's tests that need no device (scripts/ci/java-tests.sh).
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

# (fail closed: without the checksums Gradle would build unverified)
if [ ! -f android/gradle/verification-metadata.xml ] && [ "${AMP_WRITE_VERIFICATION:-}" != 1 ]; then
    echo "::error title=Gradle's dependency checksums::android/gradle/verification-metadata.xml is missing: no build without it (AMP_WRITE_VERIFICATION=1 writes it anew, to be reviewed)"
    exit 1
fi

step "No network code in the Android build (cargo tree)" offline_crates
step "The Java side's tests on the JVM (scripts/ci/java-tests.sh)" bash scripts/ci/java-tests.sh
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

# Gradle's dependency checksums written anew - only when asked for
# (AMP_WRITE_VERIFICATION=1, the file deleted first): SHA-1 as well as
# SHA-256, so the entries can be compared with the checksum files Maven
# repositories publish, over a debug and a release build (a release also
# resolves lint's artefacts); the screenshots job puts it on the branch
# "screenshots" to be reviewed and committed.
if [ ! -f android/gradle/verification-metadata.xml ]; then
    step "Gradle's dependency checksums (to review and commit)" \
        gradle_retrying -p android -PskipCargo --write-verification-metadata sha1,sha256 assembleDebug assembleRelease
fi

# F-Droid's build path: the recipe's prebuild removes the mirror of Maven
# Central, so other repositories answer - and Gradle may read other
# metadata files (a .pom for a .module, parent POMs) than CI's build did.
# A clean tree of this commit, the recipe's sed applied, a release build
# with the checksums enforced (docs/fdroid/io.github.c0decave.axrossamp.yml).
fdroid_path() {
    local tree
    tree=$(mktemp -d)
    git worktree add --detach "$tree" HEAD >/dev/null
    sed -i -e '/maven-central.storage-download.googleapis.com/d' "$tree/android/settings.gradle.kts"
    if grep -q googleapis "$tree/android/settings.gradle.kts"; then
        echo "the recipe's sed left the mirror in settings.gradle.kts"
        return 1
    fi
    grep -q "maven-central.storage-download.googleapis.com" docs/fdroid/io.github.c0decave.axrossamp.yml
    gradle_retrying -p "$tree/android" -PskipCargo -Pabis=arm64-v8a assembleRelease
    git worktree remove --force "$tree"
}
if [ -f android/gradle/verification-metadata.xml ]; then
    step "F-Droid's build path (no mirror), the checksums enforced" fdroid_path
fi

# The wrapper's distribution (for `gradle wrapper` and tools that read
# gradle-wrapper.properties): its checksum must be services.gradle.org's;
# while none is committed, the official one is told to be added.
wrapper_sum() {
    local props=android/gradle/wrapper/gradle-wrapper.properties official committed
    official=$(curl -fsSL --retry 3 "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip.sha256" | tr -d '[:space:]')
    [ "${#official}" = 64 ] || { echo "no checksum from services.gradle.org"; return 1; }
    grep -q "gradle-${GRADLE_VERSION}-bin.zip" "$props" || { echo "$props is not for Gradle $GRADLE_VERSION"; return 1; }
    committed=$(sed -n 's/^distributionSha256Sum=//p' "$props" | tr -d '[:space:]')
    if [ -z "$committed" ]; then
        echo "::warning title=Gradle wrapper::no distributionSha256Sum in $props: services.gradle.org says $official for gradle-${GRADLE_VERSION}-bin.zip"
    elif [ "$committed" != "$official" ]; then
        echo "distributionSha256Sum $committed is not services.gradle.org's $official"
        return 1
    else
        echo "the wrapper's distribution checksum is services.gradle.org's ($official)"
    fi
}
. scripts/ci/versions.env
step "The Gradle wrapper's distribution checksum" wrapper_sum
