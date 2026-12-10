# axross-amp-android: the full README

The short version: [README.md](../README.md).

[axross-amp](https://github.com/c0decave/axross-amp), axross's media player with
69 music visualizations ("faces"), on Android. The player is the desktop
program's own library crate (engine, analysis, faces, flash guard), compiled for
Android as it is; this repository adds a touch screen and the little Java an
Android app needs.

## Contents

- [Status and devices](#status-and-devices)
- [Photosensitivity](#photosensitivity)
- [Install](#install)
- [Using it](#using-it)
- [What works](#what-works)
- [What does not work yet](#what-does-not-work-yet)
- [Permissions](#permissions)
- [Privacy](#privacy)
- [Troubleshooting](#troubleshooting)
- [Screenshots](#screenshots)
- [Build](#build)
- [How the desktop crate is pinned](#how-the-desktop-crate-is-pinned)
- [Signing](#signing)
- [Releasing](#releasing)
- [CI and the supply chain](#ci-and-the-supply-chain)
- [What is verified](#what-is-verified)
- [Licence](#licence)

## Status and devices

**A pre-release.** One screen, music from a folder or picked files, played on in
the background and with the screen off; the faces full screen.

| Android | State |
|---|---|
| 9 (API 28) to 16 (API 36) | supported; CI's emulators run API 28, 34 and 36 and must pass |
| 8.0 / 8.1 (API 26 / 27) | installs; run in CI (API 26) and reported, not required; untested on phones |
| 32-bit (armeabi-v7a) | not built |

Tested in emulators by CI ([What is verified](#what-is-verified)); reports from
phones are welcome.

## Photosensitivity

> The faces move with the music. They are guarded against flashes, red flashes
> and patterns by the desktop's flash guard, with the same limits (WCAG 2.3.1 /
> 2.3.2: no more than three flashes in any second, no saturated red flash).
> **They are not guaranteed safe for everyone.** If you or anyone watching has
> epilepsy or is sensitive to flashing light, do not use them.

- Same code as on the desktop; nothing in this app turns the guard off or loosens it.
- The guard's measurements were made for a desktop screen. A phone held close
  fills more of the view; this has not been measured again.
- More: [axross-amp's notes on photosensitivity](https://github.com/c0decave/axross-amp/blob/master/docs/FLASH_SAFETY.md).

## Install

### GitHub release

Each [release](https://github.com/c0decave/axross-amp-android/releases) has:

| File | What |
|---|---|
| `axross-amp-android-X.Y.Z-arm64-v8a.apk` | the signed APK (arm64, Android 9 or later) |
| `axross-amp-android-X.Y.Z-arm64-v8a-debug.apk` | the same commit as a debug build (below) |
| `SHA256SUMS` | the checksums of both |

```sh
sha256sum -c --ignore-missing SHA256SUMS          # "...apk: OK"
apksigner verify --print-certs axross-amp-android-*-arm64-v8a.apk
# Signer #1 certificate SHA-256 digest:
#   914f2e01954356f9a8c463512779cbd2ad21d0de7cb3c6ef068de06426978d2a
adb install -r axross-amp-android-*-arm64-v8a.apk  # or open the APK on the phone
```

Opening the APK on the phone asks to allow installs from that source. The
releases are pre-releases for now.

### F-Droid

- **Our own F-Droid repository**: the signed APKs of the releases (the same
  files). F-Droid client: Settings - Repositories - +, add
  `https://c0decave.github.io/fdroid/repo`, or open https://c0decave.github.io/fdroid/
  on the phone for the link and a QR code. Check the fingerprint:
  `C365C3B1AA63656E4AC0928149D4D20777090401077668EA95C3BD154C28331B`.
- **F-Droid's own repository** (built from source): F-Droid's build passed, but
  apps are included only after three months of maintenance. Resubmission from
  2027-02-26, as a reproducible build with our signature, so installs from
  either repository update each other. Recipe and status: [docs/fdroid/](fdroid/).

### The debug APK

For reports and testing: debuggable, more in its log, signed with the build's
debug key.

- Installs as `io.github.c0decave.axrossamp.debug`, next to the release
  (`io.github.c0decave.axrossamp`).
- A new debug key at every release: uninstall the last debug APK first.
- Every CI run builds one too (artifact `axross-amp-android-debug-apk`;
  arm64-v8a and x86_64).

```sh
adb install -r app-debug.apk
adb shell am start -n io.github.c0decave.axrossamp.debug/io.github.c0decave.axrossamp.MainActivity
adb logcat -s axrossamp          # the app's own lines
```

## Using it

| Action | Result |
|---|---|
| **Folder** / **Files** | pick music with Android's pickers |
| Swipe left / right | next / previous face |
| Tap | show / hide the controls (on the picture's outer thirds it waits 0.3 s for a second tap) |
| Double tap left / right third | 10 s back / on; more taps skip on |
| **Faces** | the list of faces |
| **About** (list of faces, top right) | who made it, the version, the licence, links |
| Seek bar | heard while dragged; a tap jumps there |
| Hold previous / next | wind, faster the longer |

- Controls: title and artist, seek bar, previous, 15 s back, play / pause,
  15 s on, next, Folder, Files. They leave by themselves after a few seconds
  of music.
- Under 240 points wide (split screen, a cover screen) the row has three
  buttons: previous, play, next.

## What works

As built; to be confirmed on phones.

- **Offline, fully**: no network permission, no network code ([Privacy](#privacy)).
- **Music from a folder or files** (the Storage Access Framework): a folder
  with its subfolders, up to 5000 tracks, in natural order. The read permission
  is kept: the next start brings back the list, the track and the position,
  paused.
- **In the background**: plays on with the app hidden, the screen off and on the
  lock screen (a `mediaPlayback` foreground service with a media notification).
  The notification, the lock screen, Android 13's media controls, headsets and
  Bluetooth have play / pause, previous / next, 15 s back / on and the seek bar.
- **Formats**: MP3, FLAC, Ogg Vorbis, Opus (libopus, compiled in), AAC / ALAC in
  MP4, WAV, AIFF, CAF, MKA; decoded by symphonia, played through cpal on
  AAudio, gapless.
- **All 69 faces**, drawn by wgpu on Vulkan (Android 10+ with a GPU Vulkan
  driver) or OpenGL ES 3 (older Android, the emulator); pixel faces by shaders
  where the GPU is faster than the CPU.
- **Rotation, cutouts, system bars**: one layout for portrait and landscape,
  edge to edge, controls inside the safe insets. Turning the phone restarts
  neither the activity nor the music. Every target is at least 48 dp.
- **About**: links open in the browser, only when tapped; the app itself has no
  network permission.
- **Screen stays on** while music plays.
- **Lifecycle**: hidden, the picture stops and the music plays on; paused and
  hidden for a minute, the sound output closes until the next play.
- **Audio focus**: a call or another player pauses; a short interruption ends
  where it began; pulling the headphones out pauses.
- **A save before every end**: the player saves where it is before its process
  ends (also when the task is swiped away), waiting at most 200 ms.

## What does not work yet

- **Swiping the app out of the recent apps ends it**, the music too (the player
  lives in the activity's process: [ARCHITECTURE.md](ARCHITECTURE.md)).
- **Navigation mode change** (or, on Android 12+, a wallpaper that changes the
  system colours) ends the player's process. In front, the app restarts by
  itself and plays on (at most three times a minute). In the background it
  never pops up over another app: it plays on until brought to the front, or
  ends quietly with its place kept and a "tap to play on" notification.
  Tested in CI's emulators only.
- No system font size, no right-to-left languages (egui draws fixed sizes, left
  to right).
- No media library (MediaStore), no shuffle or repeat on screen; the face is not
  remembered between starts.
- Not in the APK (the desktop window is not, only its player): equalizer,
  playlists, internet radio, settings, colour schemes other than Classic,
  Bluetooth view.
- "Remove animations" does not calm the faces yet.
- No TalkBack: egui's AccessKit bridge needs GameActivity ([ARCHITECTURE.md](ARCHITECTURE.md)).
- A file from a provider that cannot open it in place (some cloud storage) is
  copied into the app's cache first; playing waits for the copy.

## Permissions

| Permission | Why |
|---|---|
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | the playback service that keeps music playing with the app hidden or the screen off (Android 9+, 14+) |
| `POST_NOTIFICATIONS` | the media notification (Android 13+; asked at the first play; the lock screen's and quick settings' controls work without it) |

That is all:

- **No storage permission**: the pickers hand over only what you pick.
- **No network permission**: not INTERNET, not even the network state.

## Privacy

Nothing leaves the phone. Policy: [PRIVACY.md](PRIVACY.md).

- No network code: no update check, telemetry, crash reporting, cover or lyrics
  lookup, no downloads. Android does not even let it open a socket; it works
  the same in airplane mode.
- Kept on the phone, in the app's own files: the last list picked, the track and
  the position. Removed with the app.
- CI checks every build: no HTTP or TLS crate compiled for Android, no network
  permission in the APK, emulator tests in airplane mode with the app outside
  Android's network group.

## Troubleshooting

| Problem | What to do |
|---|---|
| The picture stays black | try the other renderer and tell us which one works (below) |
| The app vanished after a swipe from recents | by design for now ([What does not work yet](#what-does-not-work-yet)) |
| A cloud file takes long to start | it is copied into the cache first |
| A new debug APK does not install | uninstall the old debug APK (a new debug key at every release) |
| A report | the debug APK's log: `adb logcat -s axrossamp` |

The renderer: Vulkan from Android 10 (API 29) on, OpenGL ES before and in the
emulator; if Vulkan failed on a device, OpenGL ES from the next start. To force
one (for the release APK, force-stop `io.github.c0decave.axrossamp`):

```sh
adb shell setprop debug.axrossamp.backend gl       # or: vulkan, auto
adb shell am force-stop io.github.c0decave.axrossamp.debug
```

## Screenshots

Taken by CI in an Android 14 emulator (Pixel 6 profile,
[screenshots.yml](../.github/workflows/screenshots.yml)), playing demo music
made by [a script](../scripts/ci/demo_audio.py): nobody's music, nothing
personal. One dark look (no light theme); no playlist view (the list is the
folder or the files picked).

| The player | With the cover | The list of faces |
|:---:|:---:|:---:|
| <img src="screenshots/player.png" width="240" alt="The player: title, artist and album, the seek bar, previous, 15 s back, pause, 15 s on, next, over the spectrum"> | <img src="screenshots/player-cover.png" width="240" alt="The player over the cover face: the track's cover (a sun over a grid) in a ring of light"> | <img src="screenshots/faces-list.png" width="240" alt="The list of faces, grouped, with the About button at its top right"> |

| About |
|:---:|
| <img src="screenshots/about.png" width="240" alt="About: the author's words, the version, the licence, links that open in the browser"> |

| Mirrored spectrum | Radial spectrum | Particle columns |
|:---:|:---:|:---:|
| <img src="screenshots/face-mirrored-spectrum.png" width="240" alt="The mirrored spectrum face"> | <img src="screenshots/face-radial-spectrum.png" width="240" alt="The radial spectrum face"> | <img src="screenshots/face-particle-columns.png" width="240" alt="The particle columns face"> |

| Synthwave | Galaxy | Skyline |
|:---:|:---:|:---:|
| <img src="screenshots/face-synthwave.png" width="240" alt="The synthwave face: a sun over a grid"> | <img src="screenshots/face-galaxy.png" width="240" alt="The galaxy face"> | <img src="screenshots/face-skyline.png" width="240" alt="The skyline face: a city at night under the moon"> |

| The media notification | The lock screen |
|:---:|:---:|
| <img src="screenshots/notification.png" width="300" alt="The notification shade's media controls: title, artist, previous, the seek bar, next, 15 s back and on, pause (no cover in it yet)"> | <img src="screenshots/lock-screen.png" width="300" alt="The lock screen's media controls"> |

<img src="screenshots/landscape.png" width="640" alt="The player in landscape: the controls over a face">

## Build

Needs:

- Rust 1.100.0 (pinned in `rust-toolchain.toml`, with the targets
  `aarch64-linux-android` and `x86_64-linux-android`);
- [cargo-ndk](https://github.com/bbqsrc/cargo-ndk) 4.1.2, CMake, JDK 17,
  Gradle 8.14.x (`scripts/ci/versions.env`);
- the Android SDK (platform 36) and the NDK in `android/gradle.properties`
  (`amp.ndkVersion`), with `ANDROID_HOME` and `ANDROID_NDK_HOME` set.

```sh
git clone --recurse-submodules https://github.com/c0decave/axross-amp-android
cd axross-amp-android
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
gradle -p android assembleDebug          # runs cargo-ndk, then packs the APK
# -> android/app/build/outputs/apk/debug/app-debug.apk
```

- No Gradle wrapper jar or scripts in the repository: only
  `android/gradle/wrapper/gradle-wrapper.properties` (Gradle 8.14.6 with its
  checksum, for F-Droid and `gradle wrapper`). CI installs Gradle itself.
- Gradle's dependencies are verified by checksum
  (`android/gradle/verification-metadata.xml`); a build without that file stops.

Without a phone: the same screen in a desktop window, and the unit tests.

```sh
cargo run --bin preview -- some/music/*.flac   # the screen in a desktop window
cargo test --lib                               # the unit tests
```

**Reproducible builds**: Rust is pinned, absolute paths are remapped in the
Rust and C parts, the release has no debug info. CI builds the release APK twice
from clean clones in different folders and compares them; a release is only
published if a clean rebuild elsewhere equals the signed APK but for its
signature. Details: [docs/fdroid/README.md](fdroid/README.md).

## How the desktop crate is pinned

- `axross-amp/` is a **git submodule**: the desktop repository at one commit.
  `Cargo.toml` depends on it by path (`axross-amp = { path = "axross-amp" }`):
  the code is used, not copied, and the recorded commit says which player an
  APK was built from.
- Why not a `git = ...` dependency: the supply-chain gate accepts only
  crates.io and this project's own path packages; a git source in `Cargo.lock`
  would be a hole in it. The gate's reviewed baseline
  (`axross-amp/security/cargo_baseline/`) comes from the same commit, and
  `scripts/check_pins.py` checks that `Cargo.lock` holds no crate the desktop's
  does not.
- It points at axross-amp's release tag `v0.17.2`: no network code in the
  Android build (`ureq`, internet radio and the updater are desktop only), and
  pin-project-lite 0.2.19 in its lock and baseline. A release of this app
  points it at a tag of axross-amp, so F-Droid fetches the same commit.

Moving to a newer player:

```sh
git -C axross-amp fetch && git -C axross-amp checkout <commit>
cargo check
# commit the submodule's new commit together with Cargo.lock
```

## Signing

The release workflow signs with a key **you** make and keep. No script makes a
key, and none belongs in the repository (`.gitignore` refuses the usual names).
An app can only be updated by an APK signed with the same key.

```sh
keytool -genkeypair -v -keystore axross-amp-release.jks -storetype PKCS12 \
  -alias axross-amp -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 axross-amp-release.jks        # the value of AMP_KEYSTORE_BASE64
keytool -list -v -keystore axross-amp-release.jks -alias axross-amp | grep SHA256
```

On GitHub, Settings → Environments → **release** (consider "Required reviewers"
so a release waits for your click), **environment secrets**:

| Secret | What it is |
|---|---|
| `AMP_KEYSTORE_BASE64` | the keystore (PKCS12 or JKS), base64 in one line |
| `AMP_KEYSTORE_PASSWORD` | the keystore's password |
| `AMP_KEY_ALIAS` | the key's alias (`axross-amp` above) |
| `AMP_KEY_PASSWORD` | the key's password (with PKCS12: the keystore's) |

Recommended **repository variable** (Settings → Secrets and variables → Actions
→ Variables):

| Variable | What it is |
|---|---|
| `AMP_CERT_SHA256` | the certificate's SHA-256 (colons or not): the release fails if the APK is signed by any other certificate |

The workflow uses no other secret (the release is made with the run's own token).

## Releasing

1. Set the version in `Cargo.toml` (and `Cargo.lock`) and `amp.versionCode` in
   `android/gradle.properties` (the build checks that they agree).
2. Give `CHANGELOG.md` its `## X.Y.Z - date` section.
3. Add `fastlane/metadata/android/<locale>/changelogs/<versionCode>.txt`
   (en-US and de-DE; 500 characters at most).
4. Tag `vX.Y.Z` and push the tag.

`release.yml` checks that tag, `Cargo.toml` and `CHANGELOG.md` name one version,
runs the whole CI, builds and signs the arm64-v8a APK, verifies the signature,
attests the provenance and makes a **draft** release with both APKs and
`SHA256SUMS`. You look at it and publish.

- `versionCode` = major * 10000 + minor * 100 + patch (0.1.1 is 101).
- Store texts and pictures: `fastlane/metadata/android/` (English, German),
  read by F-Droid from the source. Other stores: [docs/stores/](stores/).

## CI and the supply chain

`.github/workflows/ci.yml`, on every push:

1. **supply-chain**, before anything is built:
   - `scripts/check_pins.py`: every action pinned by commit SHA, the submodule a
     commit of axross-amp, the lock within the desktop's;
   - [axross's Cargo gate](https://github.com/c0decave/axross) on `Cargo.lock`:
     crates.io only, checksums, not yanked, 14 days old, RustSec / OSV, typo
     names, every `.crate` the one reviewed in the baseline; then the YARA scanners.
2. **test**: `cargo fmt --check`, clippy, the unit tests on the host.
3. **apk**: the debug APK for arm64-v8a and x86_64, uploaded as an artifact;
   the release APK built twice from clean clones and compared
   (`scripts/ci/reproducible.sh`).
4. **smoke**: emulators of Android 9, 14 and 16 (must pass) and 8.0 (reported),
   `scripts/smoke_test.sh`, no crash and no ANR after any step:
   - start, a first frame, touches, rotation and pause / resume loops;
   - music played while a file is still being copied in; background (60 s,
     300 s) and screen off;
   - media keys (pause, play, play/pause, 15 s on and back, next, previous)
     checked against the media session, also with the app on screen;
   - restart after a force-stop and after a kill, with the state back; the
     activity destroyed; a monkey;
   - the controls in portrait and landscape (`scripts/ci/controls.sh`, from the
     layout the debug APK logs): each inside the safe area, at least 48 dp, none
     overlapping, each tapped and doing its work (play / pause, 15 s back and
     on, seek bar, previous, next, Faces, About, Folder);
   - About and the list of faces turned while open; six turns while playing and
     four while paused: same process, track not reopened, position and state kept.

- The tools' versions: `scripts/ci/versions.env`; the NDK's:
  `android/gradle.properties`. A failing step leaves its reason as a job
  annotation.
- Gradle's dependencies (the Android Gradle Plugin and what it pulls in) are
  verified by checksum, reviewed ([ARCHITECTURE.md](ARCHITECTURE.md)).
- Not gated yet: the tools installed in CI (cargo-ndk with its own lock, Gradle,
  the NDK).
- The APK has no Java library: only this repository's own classes on the
  Android framework. See [ARCHITECTURE.md](ARCHITECTURE.md), "Supply chain".

## What is verified

- **By CI, on every push**: the Rust and the Gradle builds, the APK in emulators
  (API 28, 34, 36; API 26 reported), the smoke test and the controls checks
  above, airplane mode, the reproducible release build.
- **On the host**: clippy without warnings, the unit tests (gestures, the
  pickers' answers, opening documents through `/proc/self/fd` and by copy, the
  panel's layout over windows from 150 to 1400 points).
- **Only a phone can show**: touch feel, frame rates and battery, the insets on
  real cutouts, real GPUs' Vulkan drivers, how real providers answer the
  pickers, the flash guard's cost on a phone's CPU.

## Licence

Apache-2.0, as axross-amp ([LICENSE](../LICENSE)). Third parties:
[THIRD_PARTY.md](../THIRD_PARTY.md) and the full texts in
[THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md); both are also in the APK,
under `assets/licenses/`.
