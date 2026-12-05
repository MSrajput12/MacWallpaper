# Build instructions

Requirements: macOS 14 (Sonoma) or later, Xcode 15 or later. No third-party dependencies.

1. Unzip and open `MacWallpaper.xcodeproj`.
2. Select the **MacWallpaper** scheme and "My Mac".
3. Targets → MacWallpaper → Signing & Capabilities: choose your Team (or leave "Sign to Run Locally"). Change the bundle identifier `com.manish.MacWallpaper` if you like (the saver uses `<id>.saver`).
4. ⌘R to run, ⌘U for unit tests.

Command line: `Scripts/build.sh release --open` (universal arm64 + x86_64, ad-hoc signed). `Scripts/build.sh debug --test` runs the tests first.

The project has three targets: **MacWallpaper** (app), **MacWallpaperSaver** (.saver bundle, embedded in the app's Resources), **MacWallpaperTests**.

If the project file ever gets out of sync: `python3 Scripts/generate_xcodeproj.py`.

Because this code has never been compiled, if the build fails please send the first few errors – they are expected to be small.

For distribution outside your own Mac you need a Developer ID certificate and notarisation. The app is intentionally **not sandboxed** (it writes desktop pictures and installs a screen saver into ~/Library/Screen Savers); hardened runtime is enabled.
