# Building axross-amp-android

Overview: [README-full.md](README-full.md#build).

## Contents

- [Needs](#needs)
- [Build the APK](#build-the-apk)
- [Without a phone](#without-a-phone)
- [Reproducible builds](#reproducible-builds)
- [How the desktop crate is pinned](#how-the-desktop-crate-is-pinned)

## Needs

| Tool | Version, where pinned |
|---|---|
| Rust | 1.100.0, in `rust-toolchain.toml`, with the targets `aarch64-linux-android` and `x86_64-linux-android` |
| [cargo-ndk](https://github.com/bbqsrc/cargo-ndk) | 4.1.2 (`scripts/ci/versions.env`) |
| CMake, JDK 17, Gradle 8.14.x | `scripts/ci/versions.env` |
| Android SDK | platform 36 |
| Android NDK | in `android/gradle.properties` (`amp.ndkVersion`) |

- Set `ANDROID_HOME` and `ANDROID_NDK_HOME`.

## Build the APK

```sh
git clone --recurse-submodules https://github.com/c0decave/axross-amp-android
cd axross-amp-android
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
gradle -p android assembleDebug          # runs cargo-ndk, then packs the APK
# -> android/app/build/outputs/apk/debug/app-debug.apk
```

- **No Gradle wrapper jar or scripts** in the repository: only
  `android/gradle/wrapper/gradle-wrapper.properties` (Gradle 8.14.6 with its
  checksum, for F-Droid and `gradle wrapper`). CI installs Gradle itself.
- **Gradle's dependencies are verified by checksum**
  (`android/gradle/verification-metadata.xml`); a build without that file stops.

## Without a phone

The same screen in a desktop window, and the unit tests:

```sh
cargo run --bin preview -- some/music/*.flac   # the screen in a desktop window
cargo test --lib                               # the unit tests
```

## Reproducible builds

- Rust is pinned, absolute paths are remapped in the Rust and C parts, the
  release has no debug info.
- CI builds the release APK twice from clean clones in different folders and
  compares them.
- A release is only published if a clean rebuild elsewhere equals the signed
  APK but for its signature.
- Details: [docs/fdroid/README.md](fdroid/README.md).

## How the desktop crate is pinned

- **A git submodule**: `axross-amp/` is the desktop repository at one commit.
  `Cargo.toml` depends on it by path (`axross-amp = { path = "axross-amp" }`):
  the code is used, not copied, and the recorded commit says which player an
  APK was built from.
- **Why not a `git = ...` dependency**: the supply-chain gate accepts only
  crates.io and this project's own path packages; a git source in `Cargo.lock`
  would be a hole in it.
- **One baseline**: the gate's reviewed baseline
  (`axross-amp/security/cargo_baseline/`) comes from the same commit, and
  `scripts/check_pins.py` checks that `Cargo.lock` holds no crate the desktop's
  does not.
- **Now**: it points at axross-amp's release tag `v0.17.4`: no network code in
  the Android build (`ureq`, internet radio and the updater are desktop only),
  pin-project-lite 0.2.19, serde_json 1.0.157 and serde 1.0.228 in its lock
  and baseline.
- **Releases**: a release of this app points it at a tag of axross-amp, so
  F-Droid fetches the same commit.

Moving to a newer player:

```sh
git -C axross-amp fetch && git -C axross-amp checkout <commit>
cargo check
# commit the submodule's new commit together with Cargo.lock
```
