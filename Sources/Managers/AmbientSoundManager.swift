import Foundation
import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Bridges AVAudioPlayerDelegate callbacks to a closure (the manager itself is not an NSObject).
private final class AmbientPlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: ((AVAudioPlayer, Bool) -> Void)?
    var onDecodeError: ((AVAudioPlayer, Error?) -> Void)?

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish?(player, flag)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onDecodeError?(player, error)
    }
}

/// Plays one ambient sound at a time. A single AVAudioPlayer is owned; previews reuse it so sessions never overlap.
/// Audio is off by default and nothing is ever downloaded.
@MainActor
final class AmbientSoundManager: ObservableObject {
    static let supportedExtensions: [String] = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac"]

    @Published private(set) var isPlaying = false
    @Published private(set) var previewingSoundID: UUID?
    @Published var lastError: String?

    private enum Role { case ambient, preview }

    private let library: LibraryStore
    private let settings: SettingsManager
    private let delegate = AmbientPlayerDelegate()

    private var player: AVAudioPlayer?
    private var role: Role = .ambient
    private var playerSoundID: UUID?
    private var suspended = false
    private var pendingStop: DispatchWorkItem?

    init(library: LibraryStore, settings: SettingsManager) {
        self.library = library
        self.settings = settings
        delegate.onFinish = { [weak self] finished, _ in
            Task { @MainActor in self?.playerFinished(finished) }
        }
        delegate.onDecodeError = { [weak self] failed, error in
            Task { @MainActor in self?.playerFailed(failed, error: error) }
        }
    }

    // MARK: Import

    func importSounds(urls: [URL], category: String) async -> [String] {
        var errors: [String] = []
        let fm = FileManager.default
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let name = url.deletingPathExtension().lastPathComponent
            guard Self.supportedExtensions.contains(ext) else {
                errors.append("\(url.lastPathComponent): unsupported format (use mp3, m4a, aac, wav, aiff, caf or flac).")
                continue
            }
            let id = UUID()
            let storedName = "\(id.uuidString).\(ext)"
            let dest = library.paths.audio.appendingPathComponent(storedName)
            do {
                try fm.createDirectory(at: library.paths.audio, withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: dest)
            } catch {
                errors.append("\(url.lastPathComponent): could not be copied (\(error.localizedDescription)).")
                continue
            }
            // Validate it is real, decodable audio before adding it to the library.
            let seconds: Double?
            do {
                let file = try AVAudioFile(forReading: dest)
                let rate = file.processingFormat.sampleRate
                seconds = rate > 0 ? Double(file.length) / rate : nil
            } catch {
                try? fm.removeItem(at: dest)
                errors.append("\(url.lastPathComponent): not a readable audio file.")
                continue
            }
            var duration = seconds
            if duration == nil || duration == 0 {
                let asset = AVURLAsset(url: dest)
                if let t = try? await asset.load(.duration), t.isNumeric, t.seconds > 0 { duration = t.seconds }
            }
            let attrs = try? fm.attributesOfItem(atPath: dest.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value
            var sound = AmbientSound(id: id, name: name, category: category, storedFileName: storedName)
            sound.duration = duration
            sound.fileSize = size ?? 0
            library.add(sound: sound)
        }
        if !errors.isEmpty { lastError = errors.joined(separator: "\n") }
        return errors
    }

    func presentOpenPanel(category: String) {
        let panel = NSOpenPanel()
        panel.title = "Import Ambient Sounds"
        panel.message = "Choose audio files. They are copied into your MacWallpaper library."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType.audio]
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in
                guard let self = self else { return }
                _ = await self.importSounds(urls: urls, category: category)
            }
        }
    }

    // MARK: Preview

    func preview(_ id: UUID) {
        if previewingSoundID == id {
            stopPreview()
            return
        }
        guard let sound = library.ambientSounds.first(where: { $0.id == id }) else {
            lastError = "That sound is no longer in your library."
            return
        }
        // A preview always replaces whatever is playing (ambient or another preview).
        discardPlayer()
        guard let p = makePlayer(for: sound) else { return }
        p.numberOfLoops = 0
        p.volume = Float(clamp(settings.settings.ambient.volume))
        role = .preview
        playerSoundID = id
        player = p
        previewingSoundID = id
        if p.play() {
            isPlaying = true
            lastError = nil
        } else {
            discardPlayer()
            lastError = "\"\(sound.name)\" could not be played."
        }
    }

    func stopPreview() {
        guard previewingSoundID != nil else { return }
        discardPlayer()
        applySettings()
    }

    // MARK: Settings reconciliation

    /// Brings the player in line with settings.ambient. Does nothing while a preview is playing or while suspended.
    func applySettings() {
        if suspended || previewingSoundID != nil { return }
        let a = settings.settings.ambient
        guard a.isEnabled, let activeID = a.activeSoundID else {
            fadeOutAndStop()
            return
        }
        guard let sound = library.ambientSounds.first(where: { $0.id == activeID }) else {
            fadeOutAndStop()
            lastError = "The selected ambient sound is no longer in your library."
            return
        }

        if let p = player, role == .ambient, playerSoundID == activeID {
            cancelPendingStop()
            p.numberOfLoops = a.loop ? -1 : 0
            p.volume = Float(clamp(a.volume))
            if !p.isPlaying { startPlayback(p, targetVolume: a.volume) }
            return
        }

        // Different sound (or nothing yet): replace immediately so sessions never overlap.
        discardPlayer()
        guard let p = makePlayer(for: sound) else { return }
        p.numberOfLoops = a.loop ? -1 : 0
        role = .ambient
        playerSoundID = activeID
        player = p
        startPlayback(p, targetVolume: a.volume)
    }

    func setEnabled(_ on: Bool) {
        settings.update { $0.ambient.isEnabled = on }
        applySettings()
    }

    func setActive(_ id: UUID?) {
        settings.update { $0.ambient.activeSoundID = id }
        applySettings()
    }

    func setVolume(_ v: Double) {
        let value = clamp(v)
        settings.update { $0.ambient.volume = value }
        if let p = player, previewingSoundID == nil { p.volume = Float(value) }
    }

    // MARK: Sleep / lifecycle

    func suspend() {
        suspended = true
        cancelPendingStop()
        if previewingSoundID != nil {
            discardPlayer()
            return
        }
        player?.pause()
        isPlaying = false
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        applySettings()
    }

    /// Stops everything immediately without touching the saved settings.
    func stopAll() {
        discardPlayer()
    }

    // MARK: Internals

    private func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }

    private func makePlayer(for sound: AmbientSound) -> AVAudioPlayer? {
        let url = library.paths.url(for: sound)
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastError = "The file for \"\(sound.name)\" is missing. Re-import it to use it again."
            return nil
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = delegate
            p.enableRate = false
            if !p.prepareToPlay() {
                lastError = "\"\(sound.name)\" could not be prepared for playback."
                return nil
            }
            return p
        } catch {
            lastError = "\"\(sound.name)\" is damaged or unsupported (\(error.localizedDescription))."
            return nil
        }
    }

    private func startPlayback(_ p: AVAudioPlayer, targetVolume: Double) {
        let a = settings.settings.ambient
        let target = Float(clamp(targetVolume))
        if a.fadeEnabled && a.fadeSeconds > 0 {
            p.volume = 0
            if p.play() {
                p.setVolume(target, fadeDuration: a.fadeSeconds)
                isPlaying = true
                lastError = nil
            } else {
                failPlayback()
            }
        } else {
            p.volume = target
            if p.play() {
                isPlaying = true
                lastError = nil
            } else {
                failPlayback()
            }
        }
    }

    private func failPlayback() {
        discardPlayer()
        lastError = "Playback could not start."
    }

    /// Fade out (if configured) then stop; a later start cancels the pending stop.
    private func fadeOutAndStop() {
        cancelPendingStop()
        guard let p = player, role == .ambient else {
            if player == nil { isPlaying = false }
            return
        }
        let a = settings.settings.ambient
        guard a.fadeEnabled, a.fadeSeconds > 0, p.isPlaying else {
            discardPlayer()
            return
        }
        p.setVolume(0, fadeDuration: a.fadeSeconds)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                if self.player === p { self.discardPlayer() }
            }
        }
        pendingStop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + a.fadeSeconds + 0.1, execute: work)
    }

    private func cancelPendingStop() {
        pendingStop?.cancel()
        pendingStop = nil
    }

    private func discardPlayer() {
        cancelPendingStop()
        if let p = player {
            p.delegate = nil
            p.stop()
        }
        player = nil
        playerSoundID = nil
        role = .ambient
        isPlaying = false
        previewingSoundID = nil
    }

    private func playerFinished(_ finished: AVAudioPlayer) {
        guard player === finished else { return }
        let wasPreview = (role == .preview)
        discardPlayer()
        if wasPreview { applySettings() }
    }

    private func playerFailed(_ failed: AVAudioPlayer, error: Error?) {
        guard player === failed else { return }
        discardPlayer()
        lastError = "Audio decoding failed\(error.map { " (\($0.localizedDescription))" } ?? "")."
    }
}
