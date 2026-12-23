# LiveWall

A tiny, native macOS app that plays a video as your desktop wallpaper. Written in Swift 6 (`AppKit`, `SwiftUI`, `AVFoundation`) with no third-party dependencies.

There is **no menu bar icon**. You choose a video once, and LiveWall keeps it playing behind your desktop icons on every display, and starts it again every time you log in.

---

## How to use it

1. Open LiveWall and **drop a video on the window** (or click **Choose Video…**).
2. That's it. The wallpaper plays on every display and in every Space.
3. Close the window. The wallpaper keeps playing in the background, with no Dock icon.

To change or stop it, open LiveWall again from Spotlight, Launchpad or Finder. The window comes back with **Change…**, **Pause / Play**, **Remove** and **Quit**.

You can also right-click a video in Finder and choose **Open With → LiveWall**, or drop a video on the app icon.

---

## Highlights

- **Behind your icons**: One borderless window per display sits above the system wallpaper and below the desktop icons. It never takes clicks or focus. It uses public APIs only.
- **Hardware decoding**: One `AVQueuePlayer` with `AVPlayerLooper` (gapless looping) feeds a layer on each display. HEVC and H.264 are decoded by the media engine.
- **Stops when nobody can see it**: Playback pauses by itself when a full-screen app or other windows cover every display, when the displays sleep, when the screen is locked, and in Low Power Mode. It resumes instantly. There's also an optional **Pause on battery** switch.
- **Keeps going**: If macOS stops the video after an error, LiveWall starts it again by itself.
- **Your video is kept safe**: The video is copied into `~/Library/Application Support/LiveWall/`, so deleting or moving the original never breaks your wallpaper. On APFS the copy is a clone, so it takes no extra space.
- **Open at login**: Switched on by default, so the wallpaper is back after every restart, without a window. It repairs itself if you move the app. You can turn it off in the window.
- **Match lock screen**: macOS has no public API for playing your own video on the lock screen, so LiveWall sets one frame of your video as the desktop picture, which the lock screen and login window show. The lock screen then matches your wallpaper, and the right image is already there at login before LiveWall starts. Removing the wallpaper puts your old picture back. You can turn this off.
- **Same look as the other BarKit tools**: Liquid Glass on macOS 26 and later, with a `NSVisualEffectView` fallback on macOS 15.

---

## Notes

- **Formats**: Any video macOS can play (`.mp4`, `.mov`, `.m4v`). HEVC or H.264 is best. Large 4K files cost more battery than 1080p, so pick a size that suits your screen.
- **Sound**: Wallpapers are always silent. Only the picture is played, never the sound track, so plugging in or switching audio devices can't stop the wallpaper.
- **Lock screen**: The lock screen shows a still frame, not the moving video, because macOS has no public API for video there.
- **Several displays**: The same video plays on all of them, filled to each screen.
- **Not a video?** LiveWall says so and keeps your current wallpaper.

## Footprint

Measured on a MacBook with a 1280×720 H.264 clip: about `30 MB` of memory and about `3%` of one CPU core while the wallpaper is visible, and about `0.2%` while a full-screen window covers it. Larger or higher-frame-rate videos use more.

---

## Architecture

```text
Resources/AppIcon.icon/                   # Icon Composer icon (Default, Dark, Clear and Tinted styles), compiled by the build
Resources/AppIcon.icns                    # Flat fallback for builds without Xcode
Sources/
├── LiveWall/
│   └── LiveWallApp.swift                 # NSApplication entry point (LSUIElement), Open With, reopen
└── LiveWallCore/
    ├── App/
    │   ├── LiveWallApplication.swift     # Control window, main menu, activation policy
    │   ├── LiveWallModel.swift           # Current video, pause state, thumbnail and info
    │   └── LaunchContext.swift           # Tells a login launch (silent) from a user launch (window)
    ├── Wallpaper/
    │   ├── WallpaperEngine.swift         # One desktop-level window per display, shared looping player
    │   ├── PausePolicy.swift             # Pure rules for when the wallpaper should play
    │   ├── LockScreenSync.swift          # Sets a video frame as the desktop/lock screen picture
    │   └── SystemConditions.swift        # Display sleep, lock, Low Power Mode, battery
    ├── Storage/
    │   ├── WallpaperStore.swift          # Copies the video into Application Support
    │   └── Preferences.swift             # UserDefaults + SMAppService Open at login
    ├── Design/                           # Glass window and styles shared with the other BarKit tools
    └── UI/ControlView.swift              # Preview, buttons and switches
```

---

## Requirements

- A Mac with Apple silicon or Intel
- macOS 15.0+
- Xcode 26+ / Swift 6.0+ (Xcode compiles the adaptive app icon; with only the Command Line Tools the build uses a flat icon)

## Build & Install

```bash
git clone https://github.com/RafayYousafzai/livewall.git
cd livewall
./Scripts/build_app.sh
cp -Rf build/LiveWall.app /Applications/
open /Applications/LiveWall.app
```

## Run Tests

```bash
swift test
```

## License

MIT. See `LICENSE`.
