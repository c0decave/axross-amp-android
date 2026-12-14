# Changelog

## Unreleased

- **Music plays on after a call or an alarm** (review 2026-12-14). When
  another app took the sound for a moment the music paused - and stayed
  paused: the audio focus was given up on that pause, and an app that gives
  its request up is never told that the focus is free again. And had it
  been told, Android 12+ would have refused the playback service its way
  back into the foreground from the background ("Paused: Android did not
  let the music play on"), because a paused service leaves the foreground.
  Now a pause for a moment keeps the focus asked for; the system is told
  "paused, to play on" (the 7th field of the playback line), and the
  service stays in the foreground through it, for at most 10 minutes
  (`ServicePlan.HOLD_MS`; a longer call ends as a pause does). When the
  focus is back the player's thread is woken at once - also when the
  engine rested meanwhile (hidden and paused for a minute), which gets a
  new engine at the place it was. The user's own pause in such a moment
  stands, and gives the focus up as before. Tested in the player's unit
  test (the focus's calls recorded on the host), in `ServicePlanTest`, and
  in the smoke test: the focus lost and back with the app in the
  background (told to the debug APK by a broadcast only the shell may
  send), the service's foreground checked in between, then a call of the
  emulator's own.
- A document's URI no longer goes to a release's log when a provider gives
  no name for it (a debug build's line only, as elsewhere).
- **Music handed over as a list ends plays on in the background** (CI run
  48647501898, API 34): a new list handed over right as the old one ended
  left the playback service ended - "stopped" ended it at once, and the
  "playing" that followed a moment later only reached the service object
  that was being destroyed. The music played on without a foreground
  service; Android 12+ refused every later start from the background
  (`ForegroundServiceStartNotAllowedException`), and with the screen off
  the process froze at 65 s. Now the service stays 5 s after the music
  stops and plays on in the same service if music comes back in that time;
  a service asked to end counts as gone at once, so a later play starts a
  new one; the app shown with music playing and no service starts it. If
  Android still refuses the service, the music is paused - never playing
  on into a frozen process - and the app, its notification and one of its
  own say why; play (the notification's, a headset's, the app's) goes on.
  The decisions live in `ServicePlan` (no Android in it), tested on the
  JVM in CI (`scripts/ci/java-tests.sh`); the Rust side's part (the pause
  with its reason, gone again on play) in the player's unit test.
- **Smoke test**: a new list handed over as the old one ends (at once, 1 s
  and 3 s after), then the app hidden and the screen off: the same
  playback service, in the foreground, the position going on; the playback
  service's foreground checked in the background and screen-off steps too.
  A restart's `restored:` is now the running process's own line, told by
  its pid, and the log is no longer cleared between the end and the start:
  the monkey's own relaunch had said it before the clear, and the step's
  start only reached the running activity (`result code=3`) - "not
  restored" for a healthy app.
- **serde_json 1.0.157** (RUSTSEC-2026-0649, RUSTSEC-2026-0650) and
  **serde 1.0.228** (with serde_core and serde_derive; 1.0.229 was yanked
  on crates.io): the supply-chain gate refuses serde_json 1.0.154 now.
  Neither advisory reaches the app (it does not turn `raw_value` on). The
  player library moves to axross-amp 0.17.4 (the release tag `v0.17.4`),
  whose reviewed baseline accepts both - a young serde_json release, taken
  after a review of the whole 1.0.154..1.0.157 diff. Nothing the app uses
  of the player changed: 0.17.3 and 0.17.4 changed the desktop's window,
  updater, covers cache and Quit, none of them built here.

## 0.1.2 - 2026-12-04

For F-Droid: a build anyone can repeat byte for byte, and the store texts;
About; the buttons checked in portrait and landscape.

- **About** (a user's wish): the list of faces has an About button at its
  top right. It shows the author's words, word for word ("axross-amp-android
  is a fork of the bigger axross multi network suite...find more on
  https://github.com/c0decave/axross btw. the amp is also available for your
  favorite OS :-)"), the version and versionCode, the licence, and links to
  axross, this app's source, amp for other systems and the F-Droid
  repository. A link opens the browser (an ACTION_VIEW intent, only for
  the project's own https pages) and only when tapped: the app still has no
  network permission and opens no connection. Back or Close returns to the
  list.
- **Rotation, checked** (a user's question: what happens to the buttons
  between portrait and landscape). Turning the phone neither restarts the
  activity nor the music (the activity handles every configuration change
  itself). But the new checks in the emulator found three faults, fixed:
  - **On a short screen in landscape, Faces, Folder and Files did not
    react**: the bottom panel's shade reached over the top bar and took
    their taps (a safe area under about 270 points high: a small phone, or
    a larger display size). The shade now ends below the top bar, and
    where the height is short the title lines are left out so that the
    controls fit whole below the bar.
  - On a narrow screen (under 272 points) the five round buttons were
    wider than their row and ran into the edges: the gaps between them
    now shrink first.
  - Switching the navigation mode (gesture / three buttons) - or, on
    Android 12+, a wallpaper whose colours change the system's - is a
    change no manifest can list: Android makes the activity anew, and the
    app simply vanished, its music too. **Work in progress:** the player
    now saves where it is before its process ends; if the app was in
    front, a small helper in a process of its own starts it afresh once
    the old process is gone, and the music plays on if it played (at most
    three times a minute); in the background the app never pops up over
    another app: where Android makes it anew there (seen on Android 9) it
    ends quietly with its place kept and offers "tap to play on" in a
    notification; where it does not (Android 14 and 16) the music plays
    on, and the restart comes when the app is brought to the front.
    Tested in CI's emulators only (see below); not yet on a phone.
  - The player saves where it is before its process ends, whatever ends
    it (also the task swiped away from the recent apps), waiting at most
    200 ms for it.
  - Back out of the list of faces or About counts as a touch: the
    controls under it no longer left at once when the last touch was more
    than a few seconds ago.
  - Very narrow or short windows (split screen, a cover screen): under
    240 points wide the row has three buttons (previous, play, next - the
    double tap on the picture's sides still skips 15 s); a window too short
    for the top bar and the panel shows the panel alone.
  CI proves it on every push in the emulators (API 28, 34, 36): the debug
  APK logs where each control is drawn, and `scripts/ci/controls.sh`
  checks every control inside the safe area, at least 48 dp, none
  overlapping, and taps each one in portrait and landscape (play / pause,
  15 s back and on, the seek bar, previous, next, Faces, About, Folder);
  About and the list of faces are turned while open; turned six times
  while playing and four times while paused, the process, the track, the
  position and the state are kept and the track is not opened again; an
  overlay is changed (the navigation mode, the cutout's emulation on API
  28) with the app in front and playing, and with the music playing in the
  background. Unit tests sweep the panel's layout over windows from 150
  to 1400 points. The screenshots job runs the checks at four screen
  sizes and under three-button navigation and a display cutout (all 28
  passed on the final commit; the app came back by itself after each
  overlay change).
- Supply chain: pin-project-lite 0.2.19 (0.2.17 is yanked: crates.io
  yanked 0.2.7-0.2.18 for a soundness fix), here and in the axross-amp
  submodule's lock and reviewed baseline (the entry reviewed for
  axross-android-buddy; an early exception to the 14 days, decided on
  2026-12-02). **Gradle's dependencies are verified by checksum**
  (`android/gradle/verification-metadata.xml`, SHA-1 and SHA-256 of the
  483 artefacts a debug or a release build may resolve; Gradle fails on
  any other): written by CI, reviewed - 340 match Maven Central's
  published SHA-1, 123 are Google's repository's own, 2 are Google's build
  of a name Maven Central holds another upload of (transform-api, checked
  against AOSP's prebuilts) - completed with the 18 metadata files a run
  reads when another repository answers (from Maven Central, checked
  against its .sha1), and committed. No Gradle dependency changed in this
  release (AGP 8.13.0, no library in the app).
- README.md is short (what it is, screenshots, install); the full text is
  in docs/README-full.md.
- Fail closed: a build (CI) or a release without
  `android/gradle/verification-metadata.xml` stops instead of building
  unverified; CI also builds the way F-Droid's recipe does (no mirror of
  Maven Central) with the checksums enforced, and checks the Gradle
  wrapper's distribution checksum against services.gradle.org.
- About's links open the browser in a task of its own (the launcher icon
  no longer opened a browser stacked on the player).
- A frame whose reported size is absurd (once 2^32 points while the
  surface came back) is not drawn into; the player's process ends with
  `_exit` instead of running exit handlers in a process whose other
  threads still run.

- Reproducible builds: Rust is pinned (rust-toolchain.toml, 1.100.0), the
  build folder's, Cargo's and the NDK's absolute paths are remapped in the
  Rust and the C parts, and the release has no debug info (the APK's copy
  was stripped anyway). CI builds the release APK twice from clean clones
  in different folders and compares them; a release is only published if
  a clean rebuild elsewhere is the signed APK but for its signature - so
  F-Droid can ship our signed APK, and an install from GitHub, from our
  F-Droid repository or from F-Droid updates from either.
- The player library axross-amp 0.17.2 (the release tag `v0.17.2`): from
  0.17.1 the audio output comes back after it is lost and is let go while
  paused, a track without a cover gets one made in code (the Cover face),
  a log that cannot be written no longer stops the player; 0.17.2's
  Bluetooth *Keep connected* is the Linux desktop's only (not built here).
- Store texts and pictures in fastlane/metadata/android/ (English,
  German), a privacy policy (docs/PRIVACY.md), the recipe for F-Droid and
  an F-Droid repository of our own: https://c0decave.github.io/fdroid/repo
  (fingerprint C365C3B1...28331B).
- Every release has the debug APK beside the signed one
  (`-arm64-v8a-debug.apk`, in the same SHA256SUMS): debuggable, more in its
  log, installed beside the release.
- The licence list in the APK is made for the Android build again (no
  network crates since 0.1.1), with pin-project-lite 0.2.19.

## 0.1.1 - 2026-11-27

From the first phone's report on 0.1.0: the music stopped (and the app
seemed to crash) when it went to the background, and every start wanted
the files picked again.

- Music plays on in the background: with the app hidden, the screen off,
  on the lock screen. The player runs on a thread of its own for as long
  as the process lives (it no longer depends on the window, which Android
  takes away when the app is hidden), and a foreground service of the type
  mediaPlayback keeps the process while music plays.
- A media session with a media notification: play / pause, previous /
  next, 15 s back / on and the seek bar - in the notification, on the lock
  screen, in Android 13's media controls, from headsets and Bluetooth.
  Previous starts the track again when it is more than 3 s in. Android 13+
  asks for the notification permission at the first play. Media keys work
  with the app on screen too (winit kept them from the session before).
- What was picked comes back at the next start: the list, the track and
  where it was, paused (the pickers' read permission is kept; a document
  that is gone or no longer readable is said and passed over).
- Hidden, only the picture stops: the meters rest after 5 s; paused and
  hidden for a minute the sound output is closed until the next play.
- No network at all: the app asks for no network permission and has no
  network code - the desktop crate leaves its internet radio and its
  update out of the Android build (no HTTP client, no TLS). Everything
  works in airplane mode. CI fails on a network crate in the Android
  build or a network permission in the APK, and runs the emulator's tests
  offline with the app's process outside Android's network group.
- The music plays on while a picker is open; a new pick changes the track
  only when the new one is open, and one that cannot be played leaves the
  old track playing, said.
- How the app ended last time (Android 11+) is logged, and a crash or an
  ANR is said on the screen at the next start - for the next report.
- Supported: Android 9 (API 28) to 16 (API 36), tested in CI's emulators
  of API 28, 34 and 36 (and run on 26, which still installs); the smoke
  test plays on in the background (60 s and 300 s) and with the screen
  off, checks every media key against the media session and the position,
  and restarts after a force-stop and a kill.
- README with screenshots, taken by CI in an emulator with demo music
  made up by a script (screenshots.yml; the pictures in docs/screenshots).

## 0.1.0 - 2026-11-26

The first build: a proof that axross-amp's player and its visualizations run
as an Android app. Step 1 of two (see docs/ARCHITECTURE.md).

- The desktop program's library crate (engine, analysis, the 69 faces, the
  flash guard with its limits unchanged) built for Android, used through a
  git submodule - not copied.
- One touch screen for portrait and landscape: a face over the whole
  display; swipe left / right for the next / previous face, tap to show or
  hide the controls; title, seek bar, previous / play-pause / next; a list
  of the faces; touch targets of at least 48 dp; safe insets and display
  cutouts respected; the screen kept on while music plays.
- Music from a folder (with its subfolders) or from files, through the
  Storage Access Framework's pickers; no permission asked for. content://
  documents are opened by descriptor and played in place, or copied to the
  cache where a provider does not allow that.
- wgpu on Vulkan (Android 10 and later with a GPU's Vulkan driver) or
  OpenGL ES 3 (older Android, the emulator) - one of them, chosen at the
  start (`debug.axrossamp.backend` forces one); cpal on AAudio; symphonia
  with libopus.
- Lifecycle: the surface given up and made anew when the app is hidden and
  shown; the music pauses when the app is hidden (no background playback
  yet), on the loss of audio focus and when headphones are pulled out.
- CI: the supply-chain gate, the host's unit tests, debug APKs for
  arm64-v8a and x86_64, a smoke test in an emulator. A release workflow
  that signs with a key from the repository's secrets and drafts a release.

Since the first preview (the debug APK preview-0.1.0-1), after the first
reports from a phone and an audit of crashes and hangs:

- The app no longer hangs when music starts to play. Keeping the screen
  on through android-activity's window flags deadlocked the window's
  thread and Android's main thread as soon as the activity paused (the
  first track played on, nothing else answered): the screen is kept on by
  the Java side now.
- A folder picked while music is still being copied into it no longer
  holds the app up. The folder's tracks come in batches while it is read
  (the first plays at once, the list fills behind it; a newer pick ends
  the reading of an older one); every document is opened off the
  window's thread with a time limit, and a newer request sets aside an
  opening the system does not answer; a track still being written (empty,
  changed in the last 5 s, or growing between two looks) is passed over
  and tried again later; a copy where a document cannot be opened in
  place stops at 1 GiB or 60 s.
- Seeking: 15 s back and on beside play; a long press on previous or next
  winds back or on, faster the longer it is held; a double tap on the
  picture's left or right third skips 10 s (more taps skip on), with a
  hint on the picture; the seek bar is heard while it is dragged, a tap on
  it jumps there; a seek asked for while a track is still opening is done
  once it is open; past the end a skip goes on to the next track.
- Step logs and watchdogs: each step of a pick and of opening a track is
  logged with its time (file names only in debug builds); a step taking
  longer than 2 s is logged while it waits, and a main thread blocked for
  2 s logs the Java stacks and the Rust side's steps.
- Stability (an audit of crashes, hangs and races):
  - the activity destroyed - the task swiped away, bold text switched on,
    "Don't keep activities" - no longer freezes the app: the process ends
    with it (and every configuration change Android 16 knows is taken
    without a new activity); a second activity in the same process (a new
    task started over the old one) starts afresh in a new process instead
    of a second android_main that cannot draw;
  - a panic no longer ends the whole app: the library unwinds (a decoder
    thread that panics on an odd file skips that track; the window's
    thread ends the process cleanly instead of leaving music without a
    window); the debug APK is built with the release's settings (no
    overflow checks or debug assertions);
  - wgpu's errors are logged instead of ending the app; a lost graphics
    device moves the faces to the CPU, and where Vulkan failed (the window
    did not come up, the device was lost) the next start draws with
    OpenGL ES;
  - the GPU's measurement at the start runs on a thread of its own with a
    time limit (a stalling driver no longer blocks the start), and not at
    all on a software rasterizer; the audio focus and the window's flags
    are set off the window's thread;
  - hidden for 5 s, the app rests: the engine and its output stream end,
    the meters stop, the watchdogs sleep - no wakelock, no drained
    battery; shown again, a new engine opens the track where it was;
  - no sound output (a Bluetooth device that keeps dropping) is retried by
    itself every 5 to 30 s instead of for good;
  - tracks still being copied: a pause or the app hidden is no longer
    overridden by the retry, only one track is tried a round, with growing
    waits, and a copy that does not go on is given up; an empty file is a
    failure;
  - the track playing and the one queued are never let go of by the
    opener (a seek or a new output read them again); copies go to the
    cache (the system can reclaim it), 512 MiB at most; no more than 4
    documents wait on the system at once, and the Java side cancels an
    opening after 11 s; a file smaller than its provider says is still
    being copied;
  - a track that ended as a pause came does not start the next; a wind
    asked for while a track opens stays a wind.
- Tests: the decoders on files cut short and damaged (the audit's fuzz, as
  a test), the copying retries, the opener's limits; the emulator's smoke
  test now plays music with a file still being copied in, loops rotations
  and pauses, destroys the activity, runs a monkey, and fails on any ANR,
  crash or blocked main thread; the APK is checked for 16 KB alignment.
- New launcher icon: the Synthwave Sun, with a themed-icon layer for
  Android 13+.

Not in it yet: playing in the background, a media notification, lock-screen
and headset controls, the media library, anything remembered between starts.
