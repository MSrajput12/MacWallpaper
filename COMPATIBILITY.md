# Compatibility
- macOS 14.0+ (Sonoma, Sequoia, Tahoe expected; not verified on any). Apple Silicon and Intel (universal build).
- Public APIs only: NSWorkspace desktop image, AppKit windows, AVFoundation, Core Image, Vision (parallax cut-outs, images only), SMAppService, CoreLocation (optional), AppIntents.
- Formats: whatever AVFoundation/ImageIO decode on your macOS (JPEG, PNG, HEIC, TIFF, GIF stills; MP4, MOV, M4V video). WebM/MKV unsupported.
- Not possible with public APIs: replacing the lock-screen wallpaper with video, detecting the active Focus directly (use Shortcuts), native macOS dynamic-HEIC authoring.
