# Troubleshooting

Overview: [README-full.md](README-full.md#troubleshooting).

| Problem | What to do |
|---|---|
| The picture stays black | try the other renderer and tell us which one works ([below](#the-renderer)) |
| The app vanished after a swipe from recents | by design for now ([What does not work yet](FEATURES.md#what-does-not-work-yet)) |
| A cloud file takes long to start | it is copied into the cache first |
| A new debug APK does not install | uninstall the old debug APK (a new debug key at every release) |
| A report | the debug APK's log: `adb logcat -s axrossamp` |

## The renderer

- **Default**: Vulkan from Android 10 (API 29) on, OpenGL ES before and in the
  emulator.
- **Fallback**: if Vulkan failed on a device, OpenGL ES from the next start.
- **To force one**: set the property, then force-stop the app (for the release
  APK, force-stop `io.github.c0decave.axrossamp`):

```sh
adb shell setprop debug.axrossamp.backend gl       # or: vulkan, auto
adb shell am force-stop io.github.c0decave.axrossamp.debug
```
