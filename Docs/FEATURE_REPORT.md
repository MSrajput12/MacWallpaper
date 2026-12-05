# Feature implementation report

**Verification level: source written and syntax-checked only (81+ Swift files parse with 0 errors). Nothing has been compiled, run, unit-tested or hardware-tested.** "Implemented" below means code exists and is wired into the UI; it does not mean verified.

## Implemented (code present, UNVERIFIED at runtime)
Library & storage (JSON, atomic writes, backups, quarantine, schema v2 migration) · import images/videos/folders, drag-drop, duplicate detection (SHA-256 + dHash; Skip / Import Anyway / Review / Keep Existing) · thumbnails · colour extraction · preview sheet with prominent Apply (no auto-apply) · effects (blur 0–100 %, speed 0.25–2×, brightness/contrast/saturation, scaling, motion zoom/pan/Ken Burns, parallax) · live video wallpaper window per display with loop · still wallpapers via NSWorkspace · collections/favorites/recents/search/filters · playlists (interval, shuffle, repeat, schedule rules) · day/night sets with solar calculation · wallpaper of the day · multi-display manager · focus profiles (Shortcuts action + URL scheme) · ambient sound (off by default, local files) · screen saver bundle + manager · editor (image crop/rotate/flip/adjust; video trim/speed/mute/export, non-destructive) · simulated desktop preview · performance modes · launch at login · sleep/wake · settings (General/Appearance/Live/Performance/Storage/About) · app icon from supplied logo (resized only).

## Unit tests written (not run)
`Tests/SchedulingLogicTests.swift`, `Tests/ModelAndStorageTests.swift`: dynamic timeline, solar times, playlist sequencing, rules, settings tolerance, migration, hashes, crop maths, performance resolver.

## Needs hardware testing
Live window layering/Spaces/Mission Control · multi-monitor hot-plug · sleep/wake recovery · battery/thermal modes · CPU/GPU cost of blur on 4K video · parallax pointer tracking · launch at login approval flow · screen saver in legacyScreenSaver host · video export presets · location permission.

## API limitations
No public API for video lock-screen wallpapers, for reading the active Focus, or for guaranteeing per-Space wallpaper control. Screen saver cannot be activated for the user programmatically. Desktop preview is a simulation.

## Known compile risks
`AVMutableVideoComposition(asset:applyingCIFiltersWithHandler:)` and `exportAsynchronously` may emit deprecation warnings on newer SDKs; `onChange(of:)` single-parameter closures are deprecated on macOS 14 (warnings); possible SwiftUI type-checker timeouts in large view bodies; signature mismatches between files written separately.

## Build
See BUILD_INSTRUCTIONS.md.
