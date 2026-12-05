# MacWallpaper – Architecture Contract (internal, for implementers)

Native macOS app, Swift 5 language mode, SwiftUI + AppKit, **deployment target macOS 14.0**, non-sandboxed
(hardened runtime). Persistence = JSON files (no SwiftData). **There is NO Swift compiler available** while writing:
write conservative, obviously-correct Swift. Avoid exotic generics/macros/result builders tricks. Run
`python3 Scripts/swift_syntax_check.py <your files>` before finishing (syntax only).

Rules
* All observable managers: `@MainActor final class X: ObservableObject` with `@Published` (NOT `@Observable`).
* Views get dependencies via `@EnvironmentObject`. Injected at every root by `View.withAppEnvironment(_ env: AppEnvironment)`:
  `AppEnvironment, LibraryStore, StateStore, SettingsManager, DisplayManager, PerformanceManager, WallpaperCoordinator,
  ImportManager, PlaylistManager, DynamicWallpaperManager, ProfileManager, WallpaperOfTheDayManager, AmbientSoundManager,
  ScreenSaverManager, StartupManager, AppRouter, ThumbnailCache`.
* Never invent APIs on files you do not own – use only what is listed here or exists in `Sources/Models`, `Sources/Storage`.
  If you need something extra from another module, implement it privately inside your own files.
* No placeholders, no TODOs, no fake buttons. Every control must do something real. Handle empty/loading/error states.
* Never delete user originals. Never write outside `AppPaths`. No network. No analytics.
* Names must not collide with Apple types (e.g. do NOT name a type `ScreenSaverView`, `Playlist` already exists in Models etc.).
* File names = type name. Put files in the folder given in your assignment.
* Light + dark mode: use semantic colours (`Color(nsColor: .windowBackgroundColor)`, `.secondary`, materials) and `Theme`.
* Responsive layout: `LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)])`, no fixed window sizes.
* Comments only where useful.

## Existing code you can rely on (read these files first)
`Sources/Models/*` (WallpaperItem, EffectSettings, Playlist, DynamicWallpaperSet, WallpaperProfile, AppSettings, ActiveState, StateData …),
`Sources/Storage/*` (AppPaths, LibraryStore, StateStore, SettingsManager, LibraryFilter, PersistentStore, Migrator).

## Shared UI provided by lead (`Sources/Views/Shared`, `Sources/Utilities`)
* `Theme` (spacing/radius constants, `Theme.cardBackground`, `Theme.accent(for: WallpaperItem?)`).
* `extension Color { init(_ s: ColorSwatch) }`, `extension NSColor { convenience init(_ s: ColorSwatch) }`, `extension ColorSwatch { var color: Color }`.
* `ThumbnailView(item: WallpaperItem, cornerRadius: CGFloat = 12)` – async lazy thumbnail, fills its frame (aspect fill), shows kind badge optional via `.overlay`.
* `WallpaperTile(item: WallpaperItem, isSelected: Bool = false, isActive: Bool = false, showsTitle: Bool = true)` – grid tile (thumbnail + title + favourite/live/active/missing badges).
* `WallpaperPickerSheet(title: String, kindFilter: LibraryKindFilter = .all, allowsMultiple: Bool = true, preselected: [UUID] = [], onDone: @escaping ([UUID]) -> Void)` – modal picker with search.
* `SectionHeader(title:subtitle:)`, `EmptyStateView(symbol:title:message:actionTitle:action:)`, `ErrorBanner(message:onDismiss:)`, `LabeledSlider(title:value:range:format:)`.
* `AppRouter: ObservableObject` – `@Published var selection: SidebarItem`, `previewItemID: UUID?`, `desktopPreviewItemID: UUID?`,
  `editorItemID: UUID?`, `folderImportSession` is NOT here (see ImportManager). Methods: `go(_ item: SidebarItem)`, `preview(_ id: UUID)`,
  `edit(_ id: UUID)`, `showDesktopPreview(_ id: UUID?)`.
* `SidebarItem` enum: `.discover .dynamicWallpapers .liveWallpapers .yourPhotos .recentlyAdded .playlists .collections .favorites .editor .desktopPreview .displays .profiles .ambient .screenSaver .performance .settings`.
* `WallpaperSurface` (NSViewRepresentable) + `SurfaceController` (ObservableObject: `@Published currentTime: Double, duration: Double, isPlaying: Bool`;
  `play()`, `pause()`, `toggle()`, `seek(to: Double)`): real-time preview of an item with effects:
  `WallpaperSurface(item: WallpaperItem, effects: EffectSettings, controller: SurfaceController? = nil, autoplay: Bool = true, pointerParallax: Bool = true)`.
  Uses the same pipeline as the real desktop. Give it a frame; it fills it.
* `EffectsPipeline` (Sources/Effects): `static let ciContext: CIContext`; `static func apply(_ e: EffectSettings, to image: CIImage) -> CIImage`
  (blur+brightness+contrast+saturation, extent preserved); `static func blurRadius(for blur: Double, extent: CGRect) -> Double`.
* `ImageComposer` (Sources/Effects): `static func compose(source: CGImage, canvas: CGSize, effects: EffectSettings, matte: ColorSwatch?) -> CGImage?`
  renders the final desktop bitmap for `canvas` pixels honouring `effects.scaling` and pixel effects.
* `ParallaxLayerBuilder.generate(for item: WallpaperItem, paths: AppPaths) async throws -> String` (returns layer file name; Vision foreground mask).

## Engine (lead) – `Sources/WallpaperEngine`
```swift
@MainActor final class WallpaperCoordinator: ObservableObject {
  init(library: LibraryStore, state: StateStore, settings: SettingsManager, displays: DisplayManager, engine: LiveWallpaperEngine)
  @Published private(set) var lastError: String?
  /// effects nil -> item.savedEffects ?? settings.defaultEffects. source nil -> .item(itemID). transition seconds (crossfade).
  func apply(itemID: UUID, effects: EffectSettings? = nil, target: DisplayTarget = .all, source: ActiveSource? = nil, transition: TimeInterval = 0)
  func updateEffects(_ e: EffectSettings, target: DisplayTarget = .all)   // live tweak of what is on the desktop; persisted
  func clear(target: DisplayTarget = .all)                                  // remove live window / stop source
  func setMirrorAll(_ on: Bool)
  func assignment(for displayID: String) -> DisplayAssignment?
  var currentItemID: UUID? { get }       // default assignment
  func isCurrent(_ itemID: UUID) -> Bool // shown on any display
  func restoreOnLaunch(); func reconcile()
  func pauseLive(_ paused: Bool)         // user pause toggle (persisted)
  func stopDriversIfNeeded(newSource: ActiveSource) // internal; drivers need not call
}
```
Drivers (playlist/dynamic/WOTD/profile) ALWAYS call `coordinator.apply(... source: ...)`; they own the desktop only while
`state.data.active.source` equals their source. Applying anything with a different source must make a driver stop (drivers observe `state.$data`
or check the source before acting on a timer tick).

## Services (agent A) – `Sources/Services`
```swift
final class ThumbnailCache: ObservableObject { init(paths: AppPaths)
  func thumbnail(for item: WallpaperItem, url: URL, maxPixel: CGFloat) async -> NSImage?  // memory NSCache + disk JPEG, lazy
  func invalidate(_ id: UUID); func clearDiskCache() throws; func diskUsage() -> Int64 }
struct MediaProbeResult { var kind: MediaKind; var width: Int; var height: Int; var duration: Double?; var codec: String?; var frameRate: Double?; var hasAudio: Bool; var fileSize: Int64 }
enum ImportFailureReason: String { case unsupported, corrupted, unreadable, notPlayable }
struct ImportFailure: Identifiable { id; url: URL; reason: ImportFailureReason; message: String }
enum MediaProbe { static func probe(url: URL) async -> Result<MediaProbeResult, ImportFailure>
  static func isSupported(url: URL) -> Bool          // by UTType/extension: jpg jpeg png heic heif tiff tif bmp gif webp? (whatever ImageIO supports) mp4 mov m4v …
  static let imageExtensions: Set<String>; static let videoExtensions: Set<String> }
enum ContentHasher { static func sha256(of url: URL) throws -> String }   // streaming
enum PerceptualHasher { static func dHash(imageAt url: URL) -> UInt64?; static func dHash(videoAt url: URL) async -> UInt64?
  static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int }
enum DuplicateKind: Hashable { case exact, visual(distance: Int), sameMetadata }
struct DuplicateMatch: Hashable { var existingID: UUID; var kind: DuplicateKind }
struct DuplicateGroup: Identifiable { var id: UUID; var itemIDs: [UUID]; var kind: DuplicateKind }
enum DuplicateDetector {
  static func findMatch(hash: String, perceptual: UInt64?, probe: MediaProbeResult, in items: [WallpaperItem], visualThreshold: Int) -> DuplicateMatch?
  static func groups(in items: [WallpaperItem], visualThreshold: Int) -> [DuplicateGroup] }
enum ColorExtractor {
  static func extract(from url: URL, kind: MediaKind) async -> ColorPalette?     // video: uses a frame
  static func palette(from cgImage: CGImage) -> ColorPalette                    // k-means on 64px downscale
  static func quantize(rgba: [UInt8], width: Int, height: Int, k: Int) -> ColorPalette // pure, unit-tested
  struct Suggestion: Identifiable { var id: String; var name: String; var swatches: [ColorSwatch] }
  static func suggestions(for palette: ColorPalette) -> [Suggestion] }          // Vibrant / Soft / Dark / Light / Complementary
enum DuplicateDecision: String, CaseIterable { case skip, importAnyway, keepExisting }
struct ImportCandidate: Identifiable { var id = UUID(); var url: URL; var probe: MediaProbeResult; var hash: String; var perceptual: UInt64?
  var duplicate: DuplicateMatch?; var isSelected = true; var decision: DuplicateDecision = .skip; var relativeFolder: String? }
struct ImportSession: Identifiable { var id = UUID(); var candidates: [ImportCandidate]; var failures: [ImportFailure]; var isFolder: Bool; var folderName: String? }
struct ImportSummary { var imported: [UUID]; var skippedDuplicates: Int; var failures: [ImportFailure]; var collectionID: UUID? }
struct ImportProgress { var completed: Int; var total: Int; var currentName: String; var phase: String }
@MainActor final class ImportManager: ObservableObject {
  init(library: LibraryStore, settings: SettingsManager, thumbnails: ThumbnailCache)
  @Published private(set) var progress: ImportProgress?
  @Published var pendingSession: ImportSession?      // when non-nil RootView presents ImportReviewSheet (agent C)
  @Published var lastSummary: ImportSummary?; @Published var lastError: String?
  /// Entry point for pickers, drag&drop and folder import. Scans (recursive for folders), probes, hashes, finds duplicates.
  /// If isFolder, or any duplicates/failures exist -> sets pendingSession (user confirms). Otherwise imports immediately.
  func beginImport(urls: [URL], isFolder: Bool = false, category: String? = nil, collectionID: UUID? = nil) async
  /// Commit user's choices from the review sheet. `newCollectionName` creates a collection with imported items.
  func commit(_ session: ImportSession, newCollectionName: String?, addTo collectionID: UUID?, category: String?) async -> ImportSummary
  func cancelPending()
  /// For editor exports etc.: file already inside paths.edits/media; probes, hashes, thumbnails, palette, adds to library, returns item.
  func registerGeneratedFile(at url: URL, name: String, derivedFrom: UUID?, recipe: EditRecipe?) async throws -> WallpaperItem
  /// Re-run hash+palette+perceptual for items missing them (migration), in background, throttled.
  func backfillMetadata() async
  func presentOpenPanel(folder: Bool)   // NSOpenPanel then beginImport
}
enum BuiltInWallpaperGenerator { /// Renders ~14 original procedural wallpapers (Gradient/Abstract/Minimal/macOS Inspired) into paths.media
  @MainActor static func generateIfNeeded(library: LibraryStore, importer: ImportManager) async }
```
`ImportManager` also exposes `func openPanelAndImport(...)` as above. All views start imports with `importer.beginImport` / `importer.presentOpenPanel(folder:)`; drag & drop handler helper:
`extension View { func wallpaperDropTarget(_ importer: ImportManager) -> some View }` lives in agent C’s `Views/Library/DropTarget.swift`.

## System managers (agent B1 = scheduling, B2 = system) – `Sources/Managers`
```swift
// B2
struct DisplayInfo: Identifiable, Hashable { var id: String /*CGDisplay UUID string*/; var name: String; var pointSize: CGSize; var pixelSize: CGSize; var scale: CGFloat; var isMain: Bool; var frame: CGRect
  var resolutionLabel: String; var aspectRatio: Double }
@MainActor final class DisplayManager: ObservableObject { init(state: StateStore)
  @Published private(set) var displays: [DisplayInfo]; var onConfigurationChange: (() -> Void)?   // debounced ~0.8s, also records knownDisplays in state
  func screen(for id: String) -> NSScreen?; func info(for id: String) -> DisplayInfo?; static func id(for screen: NSScreen) -> String; func refresh() }
@MainActor final class PerformanceManager: ObservableObject { init(settings: SettingsManager)
  @Published private(set) var profile: PerformanceProfile; @Published private(set) var onBattery: Bool; @Published private(set) var lowPowerMode: Bool
  @Published private(set) var thermalState: ProcessInfo.ThermalState; var onProfileChange: ((PerformanceProfile) -> Void)?
  var statusText: String; func refresh()           // recompute from settings.performanceMode + power state; observes IOPS notifications (public IOKit.ps), thermal, low power, settings
  func sampleResources() -> ResourceUsage }        // struct ResourceUsage { var cpuPercent: Double; var residentMB: Double }
final class SleepWakeManager { init()  // NSWorkspace notifications, registered exactly once; removed in stop()/deinit
  var onWillSleep, onDidWake, onScreensDidSleep, onScreensDidWake, onSessionResignActive, onSessionBecomeActive: (() -> Void)?; func start(); func stop() }
@MainActor final class StartupManager: ObservableObject { @Published private(set) var statusText: String; @Published private(set) var requiresApproval: Bool
  var isEnabled: Bool; func setEnabled(_ on: Bool) throws; func refresh(); func openLoginItemsSettings(); var explanation: String }   // SMAppService.mainApp
@MainActor final class AmbientSoundManager: ObservableObject { init(library: LibraryStore, settings: SettingsManager)
  @Published private(set) var isPlaying: Bool; @Published private(set) var previewingSoundID: UUID?; @Published var lastError: String?
  func importSounds(urls: [URL], category: String) async -> [String] /*errors*/; func presentOpenPanel(category: String)
  func preview(_ id: UUID); func stopPreview(); func applySettings()  // start/stop/volume/loop/fade per settings.ambient (single AVAudioPlayer, never overlapping)
  func setEnabled(_ on: Bool); func setActive(_ id: UUID?); func setVolume(_ v: Double); func suspend(); func resume(); func stopAll() }
@MainActor final class ScreenSaverManager: ObservableObject { init(library: LibraryStore, settings: SettingsManager)
  @Published private(set) var isInstalled: Bool; @Published private(set) var installedVersion: String?; @Published var lastError: String?; @Published var lastMessage: String?
  var bundledSaverURL: URL? { get }; func installSaver() throws; func uninstallSaver() throws; func syncContent() throws
  func openScreenSaverSettings(); var compatibilityNotes: [String] { get } }
// ScreenSaver target sources live in /ScreenSaver : MacWallpaperSaverView (ScreenSaverView subclass, @objc(MacWallpaperSaverView)) and
// MacWallpaperSaverPreview (NSViewRepresentable for in-app preview of the real saver view).

// B1
enum SolarCalculator { static func sunTimes(on date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> (sunrise: Date?, sunset: Date?) }
struct City: Identifiable, Hashable { var id: String; var name: String; var country: String; var latitude: Double; var longitude: Double; var timeZoneID: String }
enum CityDatabase { static let cities: [City]; static func guess(for tz: TimeZone) -> City? }
@MainActor final class LocationProvider: NSObject, ObservableObject { func requestOnce() async throws -> GeoLocation }  // explicit user click only
@MainActor final class DynamicWallpaperManager: ObservableObject { init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator)
  @discardableResult func createSet(name: String) -> DynamicWallpaperSet; func updateSet(_ s: DynamicWallpaperSet); func deleteSet(_ id: UUID)
  func activate(_ id: UUID); func deactivate(); func isActive(_ id: UUID) -> Bool
  func resolvedTimeline(for set: DynamicWallpaperSet, on date: Date) -> [(entry: DynamicEntry, fireDate: Date)]  // sorted
  func currentEntry(for set: DynamicWallpaperSet, at date: Date) -> DynamicEntry?
  func reevaluate()    // after wake / launch / tz change; re-arms single timer; applies current entry if active
  func restoreAfterLaunch() }
@MainActor final class PlaylistManager: ObservableObject { init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator)
  @discardableResult func createPlaylist(name: String, itemIDs: [UUID]) -> Playlist; func update(_ p: Playlist); func rename(_ id: UUID, to: String); func delete(_ id: UUID)
  func add(itemIDs: [UUID], to id: UUID); func remove(itemIDs: [UUID], from id: UUID); func move(in id: UUID, from: IndexSet, to: Int)
  func start(_ id: UUID); func stop(); func pause(); func resume(); func next(); func previous()
  var activePlaylistID: UUID? { get }; var isPaused: Bool { get }; func isRunning(_ id: UUID) -> Bool
  func addRule(_ r: PlaylistScheduleRule); func updateRule(_ r: PlaylistScheduleRule); func deleteRule(_ id: UUID)
  func evaluateRules(now: Date)   // picks playlist whose rule matches; leaves current if no rule matches
  func reevaluate(); func restoreAfterLaunch() }
@MainActor final class ProfileManager: ObservableObject { init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator, ambient: AmbientSoundManager, playlists: PlaylistManager, dynamic: DynamicWallpaperManager)
  @discardableResult func createProfile(name: String, symbol: String) -> WallpaperProfile; func captureCurrent(into id: UUID); func rename(_ id: UUID, to: String, symbol: String?); func delete(_ id: UUID)
  func activate(_ id: UUID); @discardableResult func activate(named: String) -> Bool; var activeProfileID: UUID? { get }
  func handle(url: URL) -> Bool   // macwallpaper://profile/<name>  or  macwallpaper://profile?name=<name>
  static let focusIntegrationNote: String }
// plus `SwitchProfileIntent: AppIntent` (title "Switch MacWallpaper Profile", String parameter) calling AppEnvironment.shared?.profiles
@MainActor final class WallpaperOfTheDayManager: ObservableObject { init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator)
  @Published private(set) var todaysItemID: UUID?; func ensureToday(); func next(); func previous(); var canGoPrevious: Bool { get }
  func setManual(_ id: UUID); func applyToday(); func reevaluate()   // day rollover timer + NSCalendarDayChanged
  func source/isEnabled live in settings.settings.wotd (mutate through settings.update) }
```
Sleep/wake wiring, occlusion pausing and persistence restore are done by the lead in `AppEnvironment`.

## Views – `Sources/Views/<Area>`
Every root screen is a SwiftUI `View` with a no-argument init, using `@EnvironmentObject`s and filling the detail area.
Lead provides RootView (sidebar + detail switch + sheets for preview/import), menu bar, settings window wiring.
```
Agent C (Views/Library, Views/Preview, Views/Import):  DiscoverView, DynamicWallpapersView (embeds D2's DynamicSetsSection()), LiveWallpapersView, YourPhotosView,
  RecentlyAddedView, FavoritesView, CollectionsView, WallpaperPreviewSheet(itemID: UUID), ImportReviewSheet(session: ImportSession),
  DuplicateReviewView (library-wide duplicate groups; reachable from YourPhotos toolbar menu + Settings storage), DeleteWallpaperSheet(ids:), WallpaperInfoPanel(item:), EffectsPanel(effects: Binding<EffectSettings>, item: WallpaperItem?),
  View.wallpaperDropTarget(_:), LibraryToolbar (search + filters + sort + import buttons). Discover embeds D2's WallpaperOfTheDayCard().
Agent D1 (Views/Settings, Views/Tools): SettingsView (tabs/sections General, Appearance, Live Wallpaper, Performance, Storage, About; Ambient/ScreenSaver/Profiles are separate sidebar screens),
  DisplayManagerView, ProfilesView, AmbientSoundView, ScreenSaverSettingsView, PerformanceView, AboutView (uses asset image "AppLogo")
Agent D2 (Views/Editor, Views/Dynamic, Views/Playlists, Views/Desktop):  EditorView, DesktopPreviewView, PlaylistsView, DynamicSetsSection, WallpaperOfTheDayCard, WallpaperOfTheDayView
```
Reuse `WallpaperPickerSheet` for choosing wallpapers.

## Tests – `Tests/` (XCTest, `@testable import MacWallpaper`)
Each agent adds unit tests for its pure logic (file name `<Thing>Tests.swift`).
