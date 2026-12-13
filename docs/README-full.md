# axross-amp-android: the full README

The short version: [README.md](../README.md).

[axross-amp](https://github.com/c0decave/axross-amp), axross's media player with
69 music visualizations ("faces"), on Android.

- The player is the desktop program's own library crate (engine, analysis,
  faces, flash guard), compiled for Android as it is.
- This repository adds a touch screen and the little Java an Android app needs.

## Contents

- [Status and devices](#status-and-devices)
- [Photosensitivity](#photosensitivity)
- [Install](#install)
- [Using it](#using-it)
- [What works](#what-works) and [what does not work yet](#what-does-not-work-yet)
- [Permissions](#permissions) and [privacy](#privacy)
- [Troubleshooting](#troubleshooting)
- [Screenshots](#screenshots)
- [Build](#build) and [how the desktop crate is pinned](#how-the-desktop-crate-is-pinned)
- [Signing](#signing) and [releasing](#releasing)
- [CI and the supply chain](#ci-and-the-supply-chain) and [what is verified](#what-is-verified)
- [Licence](#licence)
- [All documents](#all-documents)

## Status and devices

**A pre-release.** One screen, music from a folder or picked files, played on in
the background and with the screen off; the faces full screen.

| Android | State |
|---|---|
| 9 (API 28) to 16 (API 36) | supported; CI's emulators run API 28, 34 and 36 and must pass |
| 8.0 / 8.1 (API 26 / 27) | installs; run in CI (API 26) and reported, not required; untested on phones |
| 32-bit (armeabi-v7a) | not built |

- Tested in emulators by CI ([What is verified](#what-is-verified)); reports
  from phones are welcome.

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

- **GitHub release**: the signed arm64 APK, a debug APK of the same commit and
  `SHA256SUMS`; check the sums and the signing certificate before installing.
- **Our own F-Droid repository**: the same signed APKs, with updates in the
  F-Droid client.
- **F-Droid's own repository**: built from source; resubmission from 2027-02-26.
- **The debug APK**: for reports; installs next to the release.

Details, commands and the fingerprints: [INSTALL.md](INSTALL.md).

## Using it

- **Folder** / **Files**: pick music with Android's pickers.
- **Swipe** left / right: next / previous face; **tap**: show / hide the controls.
- **Double tap** the left / right third: 10 s back / on.
- **Faces**: the list of faces; **About** at its top right.

Every gesture and button: [CONTROLS.md](CONTROLS.md).

## What works

As built; to be confirmed on phones.

- **Offline, fully**, and music from a folder (up to 5000 tracks) or files.
- **Plays on** in the background, with the screen off and on the lock screen;
  media controls in the notification, the lock screen, headsets and Bluetooth.
- **Formats**: MP3, FLAC, Ogg Vorbis, Opus, AAC / ALAC, WAV, AIFF, CAF, MKA; gapless.
- **All 69 faces** on Vulkan or OpenGL ES 3; portrait and landscape, edge to edge.
- **Picks up where you left off**: the list, the track and the position.

The full list: [FEATURES.md](FEATURES.md#what-works).

## What does not work yet

- **Swiping the app out of the recent apps ends it**, the music too.
- **A navigation mode change** ends the player's process.
- No media library, no shuffle or repeat, no TalkBack, no right-to-left languages.
- The desktop's equalizer, playlists, internet radio and settings are not in the APK.

The full list: [FEATURES.md](FEATURES.md#what-does-not-work-yet).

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

- **No network code**: no update check, telemetry, crash reporting, cover or
  lyrics lookup, no downloads. Android does not even let it open a socket; it
  works the same in airplane mode.
- **Kept on the phone**, in the app's own files: the last list picked, the track
  and the position. Removed with the app.
- **CI checks every build**: no HTTP or TLS crate compiled for Android, no
  network permission in the APK, emulator tests in airplane mode with the app
  outside Android's network group.

## Troubleshooting

- **Black picture**: try the other renderer (Vulkan or OpenGL ES).
- **Gone after a swipe from recents**: by design for now.
- **A report**: the debug APK's log, `adb logcat -s axrossamp`.

Every problem and how to force a renderer: [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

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

- **Needs**: Rust 1.100.0 (pinned), cargo-ndk, CMake, JDK 17, Gradle 8.14.x,
  the Android SDK and NDK.
- **Build**: `gradle -p android assembleDebug` runs cargo-ndk, then packs the APK.
- **Without a phone**: `cargo run --bin preview` shows the screen in a desktop window.
- **Reproducible**: CI builds the release APK twice and compares; a release
  must equal a clean rebuild but for its signature.

Steps and versions: [BUILDING.md](BUILDING.md).

### How the desktop crate is pinned

- `axross-amp/` is a **git submodule**, used by path: the code is used, not copied.
- It points at a release tag of axross-amp, so F-Droid fetches the same commit.

Why, and how to move to a newer player: [BUILDING.md](BUILDING.md#how-the-desktop-crate-is-pinned).

## Signing

- The release workflow signs with a key **you** make and keep; none is in the repository.
- Four secrets in the GitHub environment **release**; `AMP_CERT_SHA256` pins the certificate.

The commands and every secret: [RELEASING.md](RELEASING.md#signing).

## Releasing

- Version in `Cargo.toml` and `android/gradle.properties`, a `CHANGELOG.md`
  section, Fastlane changelogs, then the tag `vX.Y.Z`.
- `release.yml` builds, signs and verifies, then makes a **draft** release; you publish.

The steps: [RELEASING.md](RELEASING.md#releasing).

## CI and the supply chain

- **supply-chain** first: pinned actions and submodule, axross's Cargo gate, YARA scanners.
- **test**: fmt, clippy, the unit tests.
- **apk**: debug APKs as artifacts; the reproducible release build.
- **smoke**: emulators of Android 9, 14 and 16 (and 8.0, reported), no crash, no ANR.

What each job checks: [CI.md](CI.md).

## What is verified

- **By CI**: the builds, the APK in emulators, airplane mode, the reproducible build.
- **Only a phone can show**: touch feel, frame rates, battery, real GPU drivers.

The full list: [CI.md](CI.md#what-is-verified).

## Licence

Apache-2.0, as axross-amp ([LICENSE](../LICENSE), [NOTICE](../NOTICE)). Third parties:
[THIRD_PARTY.md](../THIRD_PARTY.md) and the full texts in
[THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md); both are also in the APK,
under `assets/licenses/`.

## All documents

| Document | What |
|---|---|
| [INSTALL.md](INSTALL.md) | release files, checks, F-Droid, the debug APK |
| [CONTROLS.md](CONTROLS.md) | gestures and buttons |
| [FEATURES.md](FEATURES.md) | what works, what does not work yet |
| [TROUBLESHOOTING.md](TROUBLESHOOTING.md) | problems, forcing a renderer |
| [BUILDING.md](BUILDING.md) | tools, build, reproducible builds, the desktop crate's pin |
| [RELEASING.md](RELEASING.md) | the signing key, secrets, the release steps |
| [CI.md](CI.md) | the CI jobs, the supply chain, what is verified |
| [ARCHITECTURE.md](ARCHITECTURE.md) | how the app is put together, and why |
| [PRIVACY.md](PRIVACY.md) | the privacy policy |
| [fdroid/](fdroid/) | F-Droid: the recipe, our own repository |
| [stores/](stores/) | other stores |
| [CHANGELOG.md](../CHANGELOG.md) | every release |
