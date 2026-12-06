<p align="center">
  <img src="Resources/Branding/MacWallpaperLogo-original.png" alt="MacWallpaper" width="128" height="128">
</p>

<h1 align="center">MacWallpaper</h1>

<p align="center"><b>Live, dynamic and still wallpapers for your Mac. Fully local, no accounts, no cloud.</b></p>

<p align="center">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-14%2B-lightgrey">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-orange">
  <img alt="arch" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-green">
</p>

<p align="center">
  <a href="https://github.com/MSrajput12/MacWallpaper/releases/latest"><b>⬇️ Download the latest release</b></a>
</p>

---

MacWallpaper is a wallpaper manager for macOS. Import images and videos, preview them with effects, and apply them as a still or **live video wallpaper**. It can also change wallpapers by time of day, on a playlist schedule, or per Focus profile.

Everything runs on your Mac. There are no accounts, no analytics and no network connections. See [Privacy](#privacy).

<!--
Add screenshots here once you have them:
<p align="center"><img src="docs/screenshots/library.png" width="720"></p>
-->

> [!NOTE]
> **Early release (1.0.x).** The app builds and runs on macOS 14+, but not every feature has been tested on every setup. Live wallpapers across several Spaces and monitors, battery modes and the screen saver need wider testing. Please report problems under [Issues](https://github.com/MSrajput12/MacWallpaper/issues). See [Known limitations](#known-limitations).

## Installation

**Requirements:** macOS 14 Sonoma or later. Apple Silicon and Intel.

1. Download `MacWallpaper-<version>.dmg` from the [latest release](https://github.com/MSrajput12/MacWallpaper/releases/latest).
2. Open the `.dmg` and drag **MacWallpaper** into **Applications**.
3. Open MacWallpaper. The window opens and a menu bar icon appears.

### If macOS says "Apple could not verify MacWallpaper is free of malware"

MacWallpaper is not notarised by Apple (that needs a paid developer account), so macOS blocks the first launch. This does not mean the app is harmful. The full source code is in this repository.

**Do not click "Move to Trash".** Click **Done**, then use one of these:

**Option 1: Terminal**

```bash
xattr -dr com.apple.quarantine /Applications/MacWallpaper.app
open /Applications/MacWallpaper.app
```

**Option 2: System Settings**

1. Open MacWallpaper once and click **Done**.
2. Go to **System Settings → Privacy & Security**.
3. Scroll down, find the message about MacWallpaper and click **Open Anyway**.
4. Enter your password and click **Open**.

## Features at a glance

| Area | What you get |
|---|---|
| **Library** | Import images, videos and whole folders, with drag and drop. Search, filters, categories, favourites, recents, collections |
| **Live wallpapers** | Video wallpaper behind your desktop icons on every display, with seamless looping |
| **Preview first** | Selecting a wallpaper only opens a preview. Nothing changes until you press **Apply Wallpaper** |
| **Effects** | Blur 0–100 %, speed 0.25×–2×, brightness, contrast, saturation, scaling (Fill, Fit, Center, Original) |
| **Motion** | Zoom, pan, Ken Burns, parallax depth for images, with intensity and speed |
| **Dynamic** | Day/night wallpaper sets that follow sunrise and sunset, or fixed clock times |
| **Playlists** | Rotate wallpapers on an interval, shuffle, repeat, schedule rules by weekday and time |
| **Wallpaper of the Day** | A fresh pick every day from your library, favourites or a collection |
| **Displays** | Same wallpaper everywhere, or a different one with its own effects on each monitor |
| **Profiles** | Switch wallpaper sets for Work, Gaming, Relax and so on, including from Shortcuts |
| **Editor** | Crop, rotate, flip, adjust images. Trim, speed, mute and export videos. Non-destructive |
| **Desktop Preview** | See a wallpaper behind a simulated menu bar, Dock, icons and widgets |
| **Ambient sound** | Optional background audio from your own files. Off by default |
| **Screen saver** | A bundled screen saver that shows your chosen wallpapers |
| **Performance** | Performance, Balanced, Battery Saver and Automatic modes |
| **Reliability** | Restores your wallpaper after restart, recovers after sleep and wake, launch at login |

## Using MacWallpaper

| Action | What happens |
|---|---|
| Click a wallpaper | Opens the preview. Nothing is applied yet |
| **Apply Wallpaper** in the preview | Sets it on the chosen display(s) |
| Close button (top left) or **Esc** | Closes the preview |
| Drag files or folders into the window | Opens the import review |
| Right-click a wallpaper | Favourite, add to collection, edit, desktop preview, show in Finder, remove |
| Menu bar icon | Pause/resume live wallpaper, next wallpaper, open the app, quit |

## Sidebar

| Section | What it does |
|---|---|
| **Discover** | Recently added, most used and recently used at a glance |
| **Dynamic Wallpapers** | Create and manage day/night sets. Choose a city or use your location for sunrise and sunset times |
| **Live Wallpapers** | All video wallpapers |
| **Your Photos** | All images |
| **Recently Added** | Newest imports first |
| **Playlists** | Build playlists, set interval, order and repeat, add schedule rules |
| **Collections** | Group wallpapers your own way |
| **Favorites** | Everything you hearted |
| **Editor** | Edit an image or video and save it as a new wallpaper |
| **Desktop Preview** | Simulated desktop with menu bar, Dock, icons and widgets |
| **Display Manager** | Per-display wallpapers and effects, display arrangement |
| **Profiles** | Save and activate wallpaper profiles |
| **Ambient Sound** | Add sound files, preview, volume, loop and fade |
| **Screen Saver** | Install, sync and configure the screen saver |
| **Performance** | Mode, frame-rate limits, pause rules, live CPU and memory |
| **Settings** | General, Appearance, Live Wallpaper, Performance, Storage, About |

## Effects in detail

- **Blur:** 0–100 %. Applied on the GPU through Core Image.
- **Playback speed:** presets 0.25×, 0.5×, 0.75×, 1×, 1.25×, 1.5×, 2× plus a free slider.
- **Colour:** brightness, contrast and saturation.
- **Scaling:** Fill, Fit, Center, Original (shown over a blurred backdrop).
- **Motion:** zoom in/out, pan, Ken Burns and parallax with intensity and speed controls. Parallax uses an on-device Vision cut-out of the main subject and works for images only.
- **Colour extraction:** each wallpaper gets a palette (dominant, secondary, accent, background). Tap a suggested swatch to use it as the app accent.

## Duplicate detection

When you import, MacWallpaper compares files by **SHA-256** (exact copies) and by a **perceptual hash** (visually similar images). For each duplicate you can **Skip**, **Import Anyway**, **Review** side by side, or **Keep Existing**. Your original files are never modified.

## Dynamic wallpapers (day / night)

Build a set of wallpapers and give each a trigger: a clock time, **sunrise** or **sunset** (with an offset in minutes). MacWallpaper calculates sun times on your Mac for a chosen city or your approximate location, and fades between wallpapers.

## Playlists and schedule rules

- Change every 5 minutes up to daily, sequential or shuffle.
- Repeat the playlist, repeat the current wallpaper, or play once.
- Schedule rules pick a playlist by weekday and time window, including overnight ranges.
- A playlist continues where it left off after relaunch.

## Focus profiles and Shortcuts

macOS has no public API that tells an app which Focus is active, so MacWallpaper does not guess. Instead, use a Shortcuts automation to switch profiles:

- Use the **Switch Wallpaper Profile** action in Shortcuts, or
- Open a URL: `macwallpaper://profile/<ProfileName>`

## Built-in editor

**Images:** crop with aspect presets (16:9, 16:10, 21:9, 4:3, 1:1) or free crop, zoom and position, rotate, flip, brightness, contrast, saturation, blur. Save as JPEG, PNG or HEIC.

**Videos:** trim start and end, change speed, mute, export an optimised copy.

Edits are **non-destructive**. The result is saved as a new wallpaper in your library and the original is never overwritten.

## Settings

- **General:** launch at login, restore last wallpaper, start live wallpaper automatically, keep the still wallpaper on quit, default scaling.
- **Appearance:** system, light or dark; accent colour (system, from wallpaper, or custom).
- **Live Wallpaper:** loop, default speed and blur, default motion, playback quality, duplicate sensitivity.
- **Performance:** mode and limits. Automatic picks Performance when plugged in and Battery Saver on battery, in Low Power Mode or under thermal pressure.
- **Storage:** library location, space used, clear thumbnail cache.

## Permissions

MacWallpaper asks only when you use the matching feature.

| Permission | Why |
|---|---|
| Location (optional) | Calculate sunrise and sunset for day/night wallpapers. You can choose a city instead |
| Login Items approval (optional) | Start at login. macOS may ask you to approve it in System Settings |

The app is **not sandboxed** because it sets desktop pictures and installs a screen saver into `~/Library/Screen Savers`. Hardened runtime is enabled. It uses public Apple APIs only.

## Privacy

- Your library, effects, playlists and settings stay in `~/Library/Application Support/MacWallpaper/`.
- Imported files are **copied** there. Your originals are never modified.
- **No network connections.** No accounts, no analytics, no tracking.
- Ambient sound is **off by default** and only plays files you add.
- Location is used on-device for sunrise and sunset only, and is optional.

## Known limitations

- A **video lock-screen wallpaper** is not possible with public macOS APIs.
- The **active Focus** cannot be read directly. Use Shortcuts or the URL scheme above.
- Live wallpaper behaviour across **multiple Spaces and monitors**, sleep/wake recovery and battery modes need wider testing on real hardware.
- The **screen saver** runs inside macOS's own screen saver host. Still images are the safest choice.
- The **Desktop Preview** is a simulation. It does not read your real desktop.
- Parallax works for images only.
- The app is **not notarised**, so the first launch needs the steps in [Installation](#installation).

## Building from source

**Prerequisites:** macOS 14 or later, Xcode 15 or later. No third-party dependencies.

```bash
git clone https://github.com/MSrajput12/MacWallpaper.git
cd MacWallpaper
open MacWallpaper.xcodeproj
```

Press **Cmd + R** in Xcode to run. To build a `.dmg` yourself:

```bash
chmod +x Scripts/*.sh
Scripts/make_dmg.sh 1.0.2
```

The result is `build/MacWallpaper-1.0.2.dmg`. To run the unit tests:

```bash
Scripts/build.sh debug --test
```

The Xcode project is generated from the folders on disk. After adding files, run `python3 Scripts/generate_xcodeproj.py`.

### Project layout

```
MacWallpaper/
├─ Sources/
│  ├─ App/              app entry, menu bar, router, startup
│  ├─ Models/           wallpaper, effects, scheduling, settings
│  ├─ Storage/          JSON stores, migrations, library and state
│  ├─ Services/         import, hashing, duplicates, thumbnails, colours
│  ├─ Effects/          Core Image pipeline, motion, parallax
│  ├─ VideoEngine/      video composition
│  ├─ WallpaperEngine/  desktop window, live engine, coordinator
│  ├─ Managers/         playlists, dynamic, profiles, displays, performance, sound
│  ├─ Views/            Library, Preview, Import, Editor, Tools, Settings
│  └─ Utilities/        theme
├─ ScreenSaver/         screen saver bundle
├─ Tests/               unit tests
├─ Resources/           assets, Info.plist, entitlements
├─ Scripts/             build, DMG, project generator
└─ Docs/                architecture and feature report
```

More documentation: [Build instructions](BUILD_INSTRUCTIONS.md) · [Installation](INSTALLATION.md) · [Troubleshooting](TROUBLESHOOTING.md) · [Compatibility](COMPATIBILITY.md) · [Changelog](CHANGELOG.md) · [Feature report](FEATURE_IMPLEMENTATION_REPORT.md)

## Troubleshooting

| Problem | Fix |
|---|---|
| macOS blocks the app on first launch | See [Installation](#installation) for the Terminal and System Settings fixes |
| Wallpaper does not change | Check the error banner. Try another file or re-import it |
| Video stutters or CPU is high | Open **Performance** and choose Balanced or Battery Saver. Avoid blur on 4K video |
| Video stops after sleep | It should resume on wake. Use pause/resume in the menu bar item, and report it if not |
| Login item does not start | Approve MacWallpaper in **System Settings → General → Login Items** |
| Sunrise/sunset looks wrong | Pick a city manually instead of using your location |
| Screen saver is blank | Press **Sync Content** in the Screen Saver page. Use still images |
| Start over | Quit the app and move `~/Library/Application Support/MacWallpaper` aside |

## Contributing

Bug reports, ideas and feature requests are welcome in [Issues](https://github.com/MSrajput12/MacWallpaper/issues).

## License

[MIT](LICENSE)
