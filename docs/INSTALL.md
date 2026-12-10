# Installing axross-amp-android

Overview: [README-full.md](README-full.md#install). The releases are pre-releases for now.

## Contents

- [GitHub release](#github-release)
- [F-Droid](#f-droid)
- [The debug APK](#the-debug-apk)

## GitHub release

Each [release](https://github.com/c0decave/axross-amp-android/releases) has:

| File | What |
|---|---|
| `axross-amp-android-X.Y.Z-arm64-v8a.apk` | the signed APK (arm64, Android 9 or later) |
| `axross-amp-android-X.Y.Z-arm64-v8a-debug.apk` | the same commit as a debug build ([below](#the-debug-apk)) |
| `SHA256SUMS` | the checksums of both |

```sh
sha256sum -c --ignore-missing SHA256SUMS          # "...apk: OK"
apksigner verify --print-certs axross-amp-android-*-arm64-v8a.apk
# Signer #1 certificate SHA-256 digest:
#   914f2e01954356f9a8c463512779cbd2ad21d0de7cb3c6ef068de06426978d2a
adb install -r axross-amp-android-*-arm64-v8a.apk  # or open the APK on the phone
```

- Opening the APK on the phone asks to allow installs from that source.

## F-Droid

| Repository | What |
|---|---|
| **Our own F-Droid repository** | the signed APKs of the releases (the same files) |
| **F-Droid's own repository** (built from source) | F-Droid's build passed, but apps are included only after three months of maintenance |

- **Add our repository**: F-Droid client: Settings - Repositories - +, add
  `https://c0decave.github.io/fdroid/repo`, or open https://c0decave.github.io/fdroid/
  on the phone for the link and a QR code.
- **Check the fingerprint**:
  `C365C3B1AA63656E4AC0928149D4D20777090401077668EA95C3BD154C28331B`.
- **F-Droid's own repository**: resubmission from 2027-02-26, as a reproducible
  build with our signature, so installs from either repository update each
  other. Recipe and status: [docs/fdroid/](fdroid/).

## The debug APK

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
