import AppKit
import Combine

/// Single entry point for putting a wallpaper on the desktop. User actions, playlists, dynamic schedules,
/// profiles and "Wallpaper of the Day" all go through here; it persists the result and drives the engine.
@MainActor
final class WallpaperCoordinator: ObservableObject {
    @Published private(set) var lastError: String?
    @Published private(set) var isBusy = false

    private let library: LibraryStore
    private let state: StateStore
    private let settings: SettingsManager
    private let displays: DisplayManager
    private let engine: LiveWallpaperEngine
    private var renderTasks: [String: Task<Void, Never>] = [:]
    private var debounce: DispatchWorkItem?

    init(library: LibraryStore, state: StateStore, settings: SettingsManager, displays: DisplayManager, engine: LiveWallpaperEngine) {
        self.library = library
        self.state = state
        self.settings = settings
        self.displays = displays
        self.engine = engine
    }

    // MARK: Queries

    var currentItemID: UUID? { state.data.active.defaultAssignment?.itemID }

    func assignment(for displayID: String) -> DisplayAssignment? {
        let a = state.data.active
        if a.mirrorAllDisplays { return a.defaultAssignment }
        return a.perDisplay[displayID] ?? a.defaultAssignment
    }

    func isCurrent(_ itemID: UUID) -> Bool {
        displays.displays.contains { assignment(for: $0.id)?.itemID == itemID }
    }

    // MARK: Apply

    func apply(itemID: UUID, effects: EffectSettings? = nil, target: DisplayTarget = .all,
               source: ActiveSource? = nil, transition: TimeInterval = 0) {
        guard let item = library.item(itemID) else { lastError = "That wallpaper is no longer in the library."; return }
        if library.isMissing(itemID) {
            lastError = "The file for “\(item.name)” is missing. Open it in the library to locate or remove it."
            return
        }
        let eff = effects ?? item.savedEffects ?? settings.settings.defaultEffects
        let assignment = DisplayAssignment(itemID: itemID, effects: eff)

        state.mutate { d in
            d.active.source = source ?? .item(itemID)
            d.active.livePausedByUser = false
            switch target {
            case .all:
                d.active.mirrorAllDisplays = true
                d.active.defaultAssignment = assignment
                d.active.perDisplay = [:]
            case .display(let id):
                if d.active.mirrorAllDisplays {
                    // Leaving mirror mode: freeze what every display currently shows.
                    d.active.mirrorAllDisplays = false
                    if let base = d.active.defaultAssignment {
                        for info in self.displays.displays where d.active.perDisplay[info.id] == nil { d.active.perDisplay[info.id] = base }
                    }
                }
                d.active.perDisplay[id] = assignment
                if d.active.defaultAssignment == nil { d.active.defaultAssignment = assignment }
            }
        }
        library.recordUse(itemID)
        lastError = nil
        render(target: target, transition: transition)
    }

    /// Live adjustment of what is on the desktop (blur, speed, motion …). Persisted; rendering is debounced.
    func updateEffects(_ e: EffectSettings, target: DisplayTarget = .all) {
        state.mutate { d in
            switch target {
            case .all:
                if var a = d.active.defaultAssignment { a.effects = e; d.active.defaultAssignment = a }
                for k in d.active.perDisplay.keys { d.active.perDisplay[k]?.effects = e }
            case .display(let id):
                if d.active.mirrorAllDisplays {
                    if var a = d.active.defaultAssignment { a.effects = e; d.active.defaultAssignment = a }
                } else if var a = d.active.perDisplay[id] ?? d.active.defaultAssignment {
                    a.effects = e; d.active.perDisplay[id] = a
                }
            }
        }
        debounce?.cancel()
        let w = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.render(target: target, transition: 0) }
        }
        debounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }

    func setMirrorAll(_ on: Bool) {
        state.mutate { d in
            if on {
                d.active.mirrorAllDisplays = true
                d.active.perDisplay = [:]
            } else {
                d.active.mirrorAllDisplays = false
                if let base = d.active.defaultAssignment {
                    for info in self.displays.displays where d.active.perDisplay[info.id] == nil { d.active.perDisplay[info.id] = base }
                }
            }
        }
        render(target: .all, transition: 0)
    }

    func clear(target: DisplayTarget = .all) {
        switch target {
        case .all:
            engine.removeAll()
            state.mutate { d in
                d.active.source = .none
                d.active.defaultAssignment = nil
                d.active.perDisplay = [:]
            }
        case .display(let id):
            engine.remove(displayID: id)
            state.mutate { $0.active.perDisplay[id] = nil }
        }
    }

    func pauseLive(_ paused: Bool) {
        state.mutate { $0.active.livePausedByUser = paused }
        if paused { engine.suspend(reason: "user") } else { engine.resume(reason: "user", reloadPlayback: false) }
    }

    var isLivePausedByUser: Bool { state.data.active.livePausedByUser }

    // MARK: Restore / reconcile

    func restoreOnLaunch() {
        guard settings.settings.restoreLastWallpaper else { return }
        guard let a = state.data.active.defaultAssignment, let item = library.item(a.itemID) else { return }
        if item.kind == .video && !settings.settings.startLiveWallpaperAutomatically { return }
        render(target: .all, transition: 0)
        if state.data.active.livePausedByUser { engine.suspend(reason: "user") }
    }

    /// Re-applies persisted assignments to whatever displays exist now (after plug/unplug, wake, resolution change).
    func reconcile() {
        engine.removeWindows(notIn: Set(displays.displays.map(\.id)))
        render(target: .all, transition: 0)
    }

    // MARK: Rendering

    private func render(target: DisplayTarget, transition: TimeInterval) {
        let infos: [DisplayInfo]
        switch target {
        case .all: infos = displays.displays
        case .display(let id): infos = displays.displays.filter { $0.id == id }
        }
        for info in infos {
            guard let screen = displays.screen(for: info.id) else { continue }
            guard let a = assignment(for: info.id), let item = library.item(a.itemID) else {
                engine.remove(displayID: info.id)
                continue
            }
            let url = library.url(for: item)
            let layerURL = library.paths.layerURL(for: item)
            renderTasks[info.id]?.cancel()
            renderTasks[info.id] = Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.engine.apply(item: item, url: url, layerURL: layerURL, effects: a.effects,
                                                display: info, screen: screen, transition: transition)
                } catch {
                    if !Task.isCancelled { self.lastError = error.localizedDescription }
                }
            }
        }
    }
}
