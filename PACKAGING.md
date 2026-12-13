# Packaging axross-amp-android

For F-Droid and anyone who builds the APK from source. The target is
F-Droid's main repository (fdroiddata); the recipe draft and its history
are in [docs/fdroid/](docs/fdroid/README.md).

## Licence

- Apache-2.0: [LICENSE](LICENSE) is the verbatim licence text, the copyright
  line is in [NOTICE](NOTICE).
- Third parties (axross-amp, the Rust crates, libopus, the fonts):
  [THIRD_PARTY.md](THIRD_PARTY.md) and the full texts in
  [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md), made for the Android
  target. All FLOSS. The APK carries LICENSE, NOTICE and both files under
  `assets/licenses/`.

## Build

Needs JDK 17, Gradle 8.14.6, the Android SDK (platform 36), NDK r28c
(28.2.13676358, `amp.ndkVersion` in `android/gradle.properties`), Rust 1.100.0
with the `aarch64-linux-android` target (`rust-toolchain.toml`), cargo-ndk
4.1.2 (`scripts/ci/versions.env`), cmake and a C compiler (libopus).

```sh
git submodule update --init                                  # axross-amp, the player
gradle -p android -Pabis=arm64-v8a assembleRelease           # android/app/build/outputs/apk/release/app-release-unsigned.apk
```

- **Submodule**: `axross-amp/` is the desktop player at a tagged commit; the
  F-Droid recipe needs `submodules: true`.
- **Gradle version**: `android/gradle/wrapper/gradle-wrapper.properties`
  (version and SHA-256; no wrapper jar or scripts in the repository).
- **Dependencies**: only the Android Gradle Plugin (Google's Maven, Maven
  Central). No AndroidX, no Google Play Services, no Firebase. The Rust side
  comes from crates.io (`Cargo.lock`, checked by the supply-chain gate).
- **Repositories**: `android/settings.gradle.kts` also lists Google's mirror
  of Maven Central (CI's answer to Maven Central's rate limit). F-Droid's
  recipe removes that line in `prebuild` (docs/fdroid/).
- **Dependency verification**: `android/gradle/verification-metadata.xml`
  pins every artifact Gradle fetches by SHA-256 (`verify-metadata` on);
  regenerated and reviewed after a version change, never switched off.
- **Signing**: a release build without the keystore in the environment stays
  unsigned (docs/RELEASING.md); F-Droid signs it, or uses ours (below).

## Tests

```sh
cargo fetch --locked                       # once, with network
cargo test --locked --offline --lib        # the unit tests: no device, no network, no display
```

- The two audio fixtures are `tests/media/sine.{mp3,flac}` (one-second tones).
- Device tests: `scripts/smoke_test.sh` and `scripts/ci/emulator.sh` (an
  emulator or a phone over ADB). Not part of a package build.

## Network and updates

- The app has **no INTERNET permission** (CI checks the merged manifest) and
  no network crate in the Android build (CI checks `cargo tree`).
- It has **no update check**: axross-amp's updater and internet radio are
  desktop only. Nothing to turn off for a store build.

## F-Droid

- **Store texts and pictures**: [fastlane/metadata/android/](fastlane/metadata/android/)
  (en-US, de-DE): title, short and full description,
  `changelogs/<versionCode>.txt`, icon, feature graphic and ten phone
  screenshots. The icon and feature graphic are made by
  `scripts/store/art.py`.
- **Versions**: `versionCode` = major * 10000 + minor * 100 + patch from
  Cargo.toml's version, also written out as `amp.versionCode` in
  `android/gradle.properties` for F-Droid's `checkupdates` (the build fails
  when they disagree). Tags are `vX.Y.Z`.
- **Recipe**: [docs/fdroid/io.github.c0decave.axrossamp.yml](docs/fdroid/io.github.c0decave.axrossamp.yml)
  (built on F-Droid's infrastructure once; the merge request waits for the
  three months of maintenance F-Droid asks for, docs/fdroid/README.md).

## Reproducible builds

- **Pinned**: Rust 1.100.0, the NDK, cargo-ndk, Gradle; absolute paths are
  remapped in the Rust (`--remap-path-prefix`) and C (`-ffile-prefix-map`)
  parts; no debug info in the release; the licence assets are files of the
  commit.
- **On CI, every push**: the unsigned release APK is built twice from clean
  clones in different folders with different Cargo homes and must be the
  same bytes (`scripts/ci/reproducible.sh twice`).
- **On a release**: a clean rebuild must equal the signed APK but for its
  signature (`scripts/ci/reproducible.sh against`, apksigcopier); v0.1.2
  passed.
- **Not yet done**: a rebuild on F-Droid's build server compared with a
  release. Once that passes, the recipe carries our signature:

  ```yaml
  Binaries: https://github.com/c0decave/axross-amp-android/releases/download/v%v/axross-amp-android-%v-arm64-v8a.apk
  AllowedAPKSigningKeys: 914f2e01954356f9a8c463512779cbd2ad21d0de7cb3c6ef068de06426978d2a
  ```

  Without it F-Droid signs with its own key, and the F-Droid APK and ours
  cannot replace each other without an uninstall.

## Proposals (not done)

- Run `fdroid build` for the newest tag in a Debian container (as F-Droid's
  build server does) and compare with the release APK
  (`apksigcopier compare`) before the resubmission.
- The test fixtures generated at build time instead of committed (F-Droid's
  reviewers may ask; docs/fdroid/README.md).
