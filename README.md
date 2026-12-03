# axross-amp-android

[axross-amp](https://github.com/c0decave/axross-amp), the music player with
69 visualizations ("faces"), on Android. It is a fork of the bigger
[axross](https://github.com/c0decave/axross) multi network suite: the
desktop player's own library crate (engine, analysis, faces, flash guard),
compiled for Android, with a touch screen around it.

- Music from a folder or from files you pick; it plays on in the
  background, with the screen off, from the notification, the lock screen
  and a headset.
- MP3, FLAC, Ogg Vorbis, Opus, AAC / ALAC, WAV, AIFF and more; gapless.
- **Fully offline**: no network permission, no network code, no tracking.
- Android 9 to 16 (arm64; 8.x installs but is untested). **A pre-release.**
  Reports from phones are welcome.

> **Photosensitivity warning.** The visualizations move with the music. They
> are limited by the desktop's flash guard (WCAG 2.3.1 / 2.3.2), but they are
> not guaranteed safe for everyone. If you or anyone watching has epilepsy
> or is sensitive to flashing light, do not use them.
> [More](docs/README-full.md#axross-amp-android-the-full-readme).

## Screenshots

| The player | The list of faces | About |
|:---:|:---:|:---:|
| <img src="docs/screenshots/player.png" width="240" alt="The player: title, artist and album, the seek bar, previous, 15 s back, pause, 15 s on, next, over the spectrum"> | <img src="docs/screenshots/faces-list.png" width="240" alt="The list of faces, grouped, with the About button at its top right"> | <img src="docs/screenshots/about.png" width="240" alt="About: the author's words, the version, the licence, links that open in the browser"> |

<img src="docs/screenshots/landscape.png" width="640" alt="The player in landscape: the controls over a face">

Taken by CI in an Android 14 emulator with made-up demo music. More (the cover,
faces, the notification, the lock screen): [the full README](docs/README-full.md#screenshots).

## Install

**F-Droid (our own repository):** in the F-Droid client, Settings -
Repositories - +, add `https://c0decave.github.io/fdroid/repo` (or open
https://c0decave.github.io/fdroid/ on the phone for the link and a QR code).
Fingerprint:
`C365C3B1AA63656E4AC0928149D4D20777090401077668EA95C3BD154C28331B`.

**APK:** download `axross-amp-android-X.Y.Z-arm64-v8a.apk` and `SHA256SUMS`
from the [releases](https://github.com/c0decave/axross-amp-android/releases),
check them, then open the APK on the phone or install it over USB:

```sh
sha256sum -c --ignore-missing SHA256SUMS      # "...apk: OK"
apksigner verify --print-certs axross-amp-android-*-arm64-v8a.apk
#   SHA-256 digest: 914f2e01954356f9a8c463512779cbd2ad21d0de7cb3c6ef068de06426978d2a
adb install -r axross-amp-android-*-arm64-v8a.apk
```

Then: "Folder" or "Files" to pick music, swipe for the next face, tap to
show or hide the controls. About (in the list of faces, top right) has the
version and the licence.

## More

- [The full README](docs/README-full.md): what works and what does not yet,
  the debug APK, permissions, privacy, building it, signing, CI and the
  supply chain, what is verified.
- [CHANGELOG.md](CHANGELOG.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
  [docs/PRIVACY.md](docs/PRIVACY.md), [docs/fdroid/](docs/fdroid/).

## Licence

Apache-2.0 ([LICENSE](LICENSE)); third parties: [THIRD_PARTY.md](THIRD_PARTY.md)
(also inside the APK, under `assets/licenses/`).
