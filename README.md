# axross-amp-android

[axross-amp](https://github.com/c0decave/axross-amp), the music player with 69
visualizations ("faces"), on Android: the desktop player's own engine, analysis,
faces and flash guard, compiled for Android, with a touch screen around it.

| The player | The list of faces | About |
|:---:|:---:|:---:|
| <img src="docs/screenshots/player.png" width="240" alt="The player: title, artist and album, the seek bar, previous, 15 s back, pause, 15 s on, next, over the spectrum"> | <img src="docs/screenshots/faces-list.png" width="240" alt="The list of faces, grouped, with the About button at its top right"> | <img src="docs/screenshots/about.png" width="240" alt="About: the author's words, the version, the licence, links that open in the browser"> |

<img src="docs/screenshots/landscape.png" width="640" alt="The player in landscape: the controls over a face">

Taken by CI in an Android 14 emulator with made-up demo music.
More pictures: [the full README](docs/README-full.md#screenshots).

## Why axross-amp-android

- **69 faces** from the desktop player, full screen, drawn on the GPU (Vulkan or OpenGL ES).
- **Fully offline**: no network permission, no network code, no tracking.
- **Plays on** in the background and with the screen off: notification, lock screen, headset.
- **Every format the desktop plays**: MP3, FLAC, Ogg Vorbis, Opus, AAC / ALAC, WAV, AIFF, CAF, MKA; gapless.
- **No storage permission**: a folder (with subfolders) or files, through Android's own pickers.
- **Picks up where you left off**: the list, the track and the position come back at the next start.
- **Made for touch**: swipe for the next face, double tap a side for 10 s, every target 48 dp or more.
- **Flash guard built in**: the desktop's WCAG 2.3.1 / 2.3.2 guard, never turned off.
- **Verifiable releases**: signed, reproducible APKs with `SHA256SUMS`, and our own F-Droid repository.
- **Small and open**: the desktop crate used as is, a gated supply chain, no Java library; Apache-2.0.

## Quickstart

Android 9 to 16, arm64 phones. **A pre-release**: reports from phones are welcome.

| Channel | How |
|---|---|
| F-Droid (our own repository) | F-Droid client: Settings - Repositories - +, add `https://c0decave.github.io/fdroid/repo` (or open https://c0decave.github.io/fdroid/ on the phone for a QR code). Fingerprint `C365C3B1AA63656E4AC0928149D4D20777090401077668EA95C3BD154C28331B` |
| GitHub release | `axross-amp-android-X.Y.Z-arm64-v8a.apk` and `SHA256SUMS` from the [releases](https://github.com/c0decave/axross-amp-android/releases) |

Check and install the APK from a computer (or open it on the phone):

```sh
sha256sum -c --ignore-missing SHA256SUMS                     # prints "...apk: OK"
apksigner verify --print-certs axross-amp-android-*-arm64-v8a.apk
#   SHA-256 digest: 914f2e01954356f9a8c463512779cbd2ad21d0de7cb3c6ef068de06426978d2a
adb install -r axross-amp-android-*-arm64-v8a.apk            # install over USB debugging
```

First run:

- **Folder** or **Files**: pick your music (a folder is read with its subfolders).
- **Swipe** left / right: the next / previous face.
- **Tap**: show or hide the controls; **Faces** opens the list of faces.
- **About** (the list of faces, top right): the version, the licence and links.

## Safety

> **Photosensitivity warning.** The faces move with the music. The flash guard
> limits them, but they are not guaranteed safe for everyone: with epilepsy or
> sensitivity to flashing light, do not use them. [More](docs/README-full.md#photosensitivity).

## More

- [The full README](docs/README-full.md): features and limits, the debug APK,
  permissions, privacy, building, signing, CI and the supply chain.
- [CHANGELOG.md](CHANGELOG.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
  [docs/PRIVACY.md](docs/PRIVACY.md), [docs/fdroid/](docs/fdroid/).

## Licence and support

- Apache-2.0 ([LICENSE](LICENSE), [NOTICE](NOTICE)); third parties: [THIRD_PARTY.md](THIRD_PARTY.md)
  (also in the APK, under `assets/licenses/`).
- Building from source, F-Droid, reproducible builds: [PACKAGING.md](PACKAGING.md).
- Bugs and reports from phones: [GitHub issues](https://github.com/c0decave/axross-amp-android/issues).
