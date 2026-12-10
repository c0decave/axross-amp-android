#!/usr/bin/env bash
# The Java side's tests that need no device (ci.yml, job apk, via apk.sh):
# the classes whose decisions are kept free of Android (ServicePlan, the
# playback service's), compiled with the JDK alone and run on the JVM - no
# test library, so nothing new for Gradle's verified dependencies.
#
#   scripts/ci/java-tests.sh
#
# Each test is a class with a main() in android/app/src/test/java that
# throws on the first check that does not hold.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PKG=io/github/c0decave/axrossamp
MAIN=$ROOT/android/app/src/main/java/$PKG
TEST=$ROOT/android/app/src/test/java/$PKG
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

# (the Android-free classes, each tested; a test of a class with an Android
# import would not compile here - which is the point)
javac --release 17 -Xlint:all -Werror -d "$OUT" \
    "$MAIN/ServicePlan.java" \
    "$TEST/ServicePlanTest.java"
java -cp "$OUT" io.github.c0decave.axrossamp.ServicePlanTest
