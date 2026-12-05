# Changelog
## 1.0.0 (unreleased, not yet compiled)
- Rebuilt from MaRKLiveWallpaper as MacWallpaper: new architecture, library, import, preview-before-apply, effects, live engine, playlists, day/night, wallpaper of the day, multi-display, profiles, ambient sound, screen saver, editor, desktop preview, performance modes, settings, tests.
- Data schema v2 with tolerant decoding and migration from v1.

## 1.0.1 (first fixes after first compile on a Mac)
- Fixed duplicate SaverConfig/Preview declarations, ImportFailure not conforming to Error, duplicate library helper files.
- Fixed crash when starting a live wallpaper (DesktopWindow used a non-inherited NSWindow initializer).
- Video blur/colour effects now swap the composition on the live player (no rebuild, no black flash).
- Preview sheet: close (X) button at top-left, Esc closes, layout no longer overflows the side panel.
- Detail area is now nearly opaque so Settings and tool screens are readable.

## 1.0.2
- Sidebar rewritten with explicit buttons (the selection-tag List did not register clicks).
