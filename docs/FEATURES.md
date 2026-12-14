# Features and limits

Overview: [README-full.md](README-full.md#what-works).

## Contents

- [What works](#what-works)
- [What does not work yet](#what-does-not-work-yet)

## What works

As built; to be confirmed on phones.

| Area | What |
|---|---|
| **Offline, fully** | no network permission, no network code ([Privacy](README-full.md#privacy)) |
| **Music from a folder or files** | the Storage Access Framework: a folder with its subfolders, up to 5000 tracks, in natural order |
| **Remembered** | the read permission is kept: the next start brings back the list, the track and the position, paused |
| **In the background** | plays on with the app hidden, the screen off and on the lock screen (a `mediaPlayback` foreground service with a media notification) |
| **Media controls** | the notification, the lock screen, Android 13's media controls, headsets and Bluetooth: play / pause, previous / next, 15 s back / on and the seek bar |
| **Formats** | MP3, FLAC, Ogg Vorbis, Opus (libopus, compiled in), AAC / ALAC in MP4, WAV, AIFF, CAF, MKA; decoded by symphonia, played through cpal on AAudio, gapless |
| **All 69 faces** | drawn by wgpu on Vulkan (Android 10+ with a GPU Vulkan driver) or OpenGL ES 3 (older Android, the emulator); pixel faces by shaders where the GPU is faster than the CPU |
| **Rotation, cutouts, system bars** | one layout for portrait and landscape, edge to edge, controls inside the safe insets; turning the phone restarts neither the activity nor the music; every target is at least 48 dp |
| **About** | links open in the browser, only when tapped; the app itself has no network permission |
| **Screen stays on** | while music plays |
| **Lifecycle** | hidden, the picture stops and the music plays on; paused and hidden for a minute, the sound output closes until the next play |
| **Audio focus** | a call or another player pauses; a short interruption (a call, an alarm: up to 10 minutes) ends where it began - the music plays on by itself, also in the background; pulling the headphones out pauses |
| **A save before every end** | the player saves where it is before its process ends (also when the task is swiped away), waiting at most 200 ms |

## What does not work yet

- **Swiping the app out of the recent apps ends it**, the music too (the player
  lives in the activity's process: [ARCHITECTURE.md](ARCHITECTURE.md)).
- **Navigation mode change** (or, on Android 12+, a wallpaper that changes the
  system colours) ends the player's process. Tested in CI's emulators only.
  - In front: the app restarts by itself and plays on (at most three times a minute).
  - In the background: it never pops up over another app; it plays on until
    brought to the front, or ends quietly with its place kept and a "tap to
    play on" notification.
- **No system font size, no right-to-left languages** (egui draws fixed sizes,
  left to right).
- **No media library** (MediaStore), no shuffle or repeat on screen; the face is
  not remembered between starts.
- **Not in the APK** (the desktop window is not, only its player): equalizer,
  playlists, internet radio, settings, colour schemes other than Classic,
  Bluetooth view.
- **"Remove animations"** does not calm the faces yet.
- **No TalkBack**: egui's AccessKit bridge needs GameActivity ([ARCHITECTURE.md](ARCHITECTURE.md)).
- **Cloud files**: a file from a provider that cannot open it in place (some
  cloud storage) is copied into the app's cache first; playing waits for the copy.
