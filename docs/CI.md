# CI, supply chain and what is verified

Overview: [README-full.md](README-full.md#ci-and-the-supply-chain).

## Contents

- [The jobs](#the-jobs)
- [Notes](#notes)
- [What is verified](#what-is-verified)

## The jobs

`.github/workflows/ci.yml`, on every push:

| Job | What it runs |
|---|---|
| 1. **supply-chain**, before anything is built | `scripts/check_pins.py`: every action pinned by commit SHA, the submodule a commit of axross-amp, the lock within the desktop's |
| | [axross's Cargo gate](https://github.com/c0decave/axross) on `Cargo.lock`: crates.io only, checksums, not yanked, 14 days old, RustSec / OSV, typo names, every `.crate` the one reviewed in the baseline; then the YARA scanners |
| 2. **test** | `cargo fmt --check`, clippy, the unit tests on the host |
| 3. **apk** | the debug APK for arm64-v8a and x86_64, uploaded as an artifact; the release APK built twice from clean clones and compared (`scripts/ci/reproducible.sh`) |
| 4. **smoke** | emulators of Android 9, 14 and 16 (must pass) and 8.0 (reported), `scripts/smoke_test.sh`, no crash and no ANR after any step ([below](#the-smoke-test)) |

### The smoke test

- **Start**: a first frame, touches, rotation and pause / resume loops.
- **Playing**: music played while a file is still being copied in; background
  (60 s, 300 s) and screen off.
- **Media keys** (pause, play, play/pause, 15 s on and back, next, previous):
  checked against the media session, also with the app on screen.
- **Restarts**: after a force-stop and after a kill, with the state back; the
  activity destroyed; a monkey.
- **The controls** in portrait and landscape (`scripts/ci/controls.sh`, from the
  layout the debug APK logs): each inside the safe area, at least 48 dp, none
  overlapping, each tapped and doing its work (play / pause, 15 s back and
  on, seek bar, previous, next, Faces, About, Folder).
- **Turning**: About and the list of faces turned while open; six turns while
  playing and four while paused: same process, track not reopened, position
  and state kept.

## Notes

- **Versions**: the tools' in `scripts/ci/versions.env`; the NDK's in
  `android/gradle.properties`.
- **Failures**: a failing step leaves its reason as a job annotation.
- **Gradle's dependencies** (the Android Gradle Plugin and what it pulls in) are
  verified by checksum, reviewed ([ARCHITECTURE.md](ARCHITECTURE.md)).
- **Not gated yet**: the tools installed in CI (cargo-ndk with its own lock,
  Gradle, the NDK).
- **No Java library** in the APK: only this repository's own classes on the
  Android framework. See [ARCHITECTURE.md](ARCHITECTURE.md), "Supply chain".

## What is verified

| Where | What |
|---|---|
| **By CI, on every push** | the Rust and the Gradle builds, the APK in emulators (API 28, 34, 36; API 26 reported), the smoke test and the controls checks above, airplane mode, the reproducible release build |
| **On the host** | clippy without warnings, the unit tests (gestures, the pickers' answers, opening documents through `/proc/self/fd` and by copy, the panel's layout over windows from 150 to 1400 points) |
| **Only a phone can show** | touch feel, frame rates and battery, the insets on real cutouts, real GPUs' Vulkan drivers, how real providers answer the pickers, the flash guard's cost on a phone's CPU |
