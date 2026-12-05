import AppKit
import SwiftUI
import Combine

/// Composition root: owns every manager, wires them together once, and drives launch / sleep / wake / quit.
@MainActor
final class AppEnvironment: ObservableObject {
    static var shared: AppEnvironment?

    let paths: AppPaths
    let library: LibraryStore
    let state: StateStore
    let settings: SettingsManager
    let displays: DisplayManager
    let performance: PerformanceManager
    let engine: LiveWallpaperEngine
    let coordinator: WallpaperCoordinator
    let thumbnails: ThumbnailCache
    let importer: ImportManager
    let playlists: PlaylistManager
    let dynamic: DynamicWallpaperManager
    let profiles: ProfileManager
    let wotd: WallpaperOfTheDayManager
    let ambient: AmbientSoundManager
    let screenSaver: ScreenSaverManager
    let startup: StartupManager
    let router = AppRouter()
    private let sleepWake = SleepWakeManager()
    private var cancellables = Set<AnyCancellable>()
    private var migrationOutcome = Migrator.Outcome()
    @Published var startupWarning: String?

    init() {
        let paths = AppPaths.standard
        do { try paths.prepare() } catch { NSLog("MacWallpaper: could not create storage folders: \(error)") }
        self.paths = paths
        library = LibraryStore(paths: paths)
        state = StateStore(paths: paths)
        settings = SettingsManager(paths: paths)

        var stateData = state.load()
        migrationOutcome = library.load(state: &stateData)
        state.adopt(stateData)
        startupWarning = [library.loadWarning, state.loadWarning, settings.loadWarning].compactMap { $0 }.first

        displays = DisplayManager(state: state)
        performance = PerformanceManager(settings: settings)
        engine = LiveWallpaperEngine(paths: paths, displays: displays)
        coordinator = WallpaperCoordinator(library: library, state: state, settings: settings, displays: displays, engine: engine)
        thumbnails = ThumbnailCache(paths: paths)
        importer = ImportManager(library: library, settings: settings, thumbnails: thumbnails)
        ambient = AmbientSoundManager(library: library, settings: settings)
        playlists = PlaylistManager(library: library, state: state, settings: settings, coordinator: coordinator)
        dynamic = DynamicWallpaperManager(library: library, state: state, settings: settings, coordinator: coordinator)
        profiles = ProfileManager(library: library, state: state, settings: settings, coordinator: coordinator,
                                  ambient: ambient, playlists: playlists, dynamic: dynamic)
        wotd = WallpaperOfTheDayManager(library: library, state: state, settings: settings, coordinator: coordinator)
        screenSaver = ScreenSaverManager(library: library, settings: settings)
        startup = StartupManager()
        AppEnvironment.shared = self
        wire()
    }

    // MARK: Wiring (everything is registered exactly once)

    private func wire() {
        engine.settingsProvider = { [weak self] in self?.settings.settings ?? AppSettings() }
        engine.setPerformance(performance.profile)
        performance.onProfileChange = { [weak self] p in self?.engine.setPerformance(p) }

        displays.onConfigurationChange = { [weak self] in
            guard let self else { return }
            self.coordinator.reconcile()
        }

        sleepWake.onWillSleep = { [weak self] in
            guard let self else { return }
            if self.settings.settings.pauseWhenSleeping { self.engine.suspend(reason: "sleep") }
            self.ambient.suspend()
            self.flushAll()
        }
        sleepWake.onDidWake = { [weak self] in
            // Give macOS a moment to bring displays and GPU back before rebuilding players.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let self else { return }
                self.displays.refresh()
                self.engine.resume(reason: "sleep", reloadPlayback: true)
                self.coordinator.reconcile()
                self.ambient.resume()
                self.dynamic.reevaluate()
                self.playlists.reevaluate()
                self.wotd.reevaluate()
                self.performance.refresh()
            }
        }
        sleepWake.onScreensDidSleep = { [weak self] in self?.engine.suspend(reason: "screens") }
        sleepWake.onScreensDidWake = { [weak self] in self?.engine.resume(reason: "screens", reloadPlayback: false) }
        sleepWake.onSessionResignActive = { [weak self] in self?.engine.suspend(reason: "session") }
        sleepWake.onSessionBecomeActive = { [weak self] in self?.engine.resume(reason: "session", reloadPlayback: false) }
        sleepWake.start()

        settings.$settings.sink { [weak self] s in
            self?.applyAppearance(s)
            self?.engine.updatePlaybackState()
        }.store(in: &cancellables)
    }

    func applyAppearance(_ s: AppSettings) {
        switch s.appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Lifecycle

    /// Called once from the app delegate after launch.
    func start() {
        applyAppearance(settings.settings)
        coordinator.restoreOnLaunch()
        dynamic.restoreAfterLaunch()
        playlists.restoreAfterLaunch()
        wotd.reevaluate()
        ambient.applySettings()
        Task {
            await BuiltInWallpaperGenerator.generateIfNeeded(library: library, importer: importer)
            if migrationOutcome.needsHashBackfill || migrationOutcome.needsPaletteBackfill {
                await importer.backfillMetadata()
            }
        }
    }

    func flushAll() {
        library.flush(); state.flush(); settings.flush()
    }

    /// Persist state and keep still wallpapers alive after quitting.
    func shutdown() async {
        flushAll()
        ambient.stopAll()
        if settings.settings.commitStillWallpaperOnQuit {
            await engine.commitStillWallpapersOnQuit()
        }
        engine.removeAll()
    }

    // MARK: Convenience used by views

    var currentItem: WallpaperItem? { coordinator.currentItemID.flatMap { library.item($0) } }
}

extension View {
    /// Injects every shared object. Use on every root (window, menu bar, sheets in separate windows).
    @MainActor
    func withAppEnvironment(_ env: AppEnvironment) -> some View {
        self
            .environmentObject(env)
            .environmentObject(env.library)
            .environmentObject(env.state)
            .environmentObject(env.settings)
            .environmentObject(env.displays)
            .environmentObject(env.performance)
            .environmentObject(env.coordinator)
            .environmentObject(env.importer)
            .environmentObject(env.playlists)
            .environmentObject(env.dynamic)
            .environmentObject(env.profiles)
            .environmentObject(env.wotd)
            .environmentObject(env.ambient)
            .environmentObject(env.screenSaver)
            .environmentObject(env.startup)
            .environmentObject(env.router)
            .environmentObject(env.thumbnails)
    }
}
