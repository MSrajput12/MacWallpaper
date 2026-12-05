# Installation
1. Build (see BUILD_INSTRUCTIONS.md) and drag `MacWallpaper.app` to `/Applications`.
2. Because a locally built app is ad-hoc signed, first launch: right-click → Open → Open.
3. Optional: Settings → General → "Launch MacWallpaper at login" (uses SMAppService; macOS may ask for approval in System Settings → General → Login Items).
4. Optional screen saver: Screen Saver page → Install, then choose "MacWallpaperSaver" in System Settings → Screen Saver. MacWallpaper never changes your active screen saver itself.

Data lives in `~/Library/Application Support/MacWallpaper`. Imported files are copied there; your originals are never modified. Removing the app does not remove this folder.
