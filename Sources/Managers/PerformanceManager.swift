import Foundation
import AppKit
import Combine
import IOKit.ps
import Darwin

struct ResourceUsage: Equatable {
    var cpuPercent: Double
    var residentMB: Double
}

/// Pure decision logic, kept free of system calls so it can be unit tested.
enum PerformanceProfileResolver {
    static let lowBatteryThreshold = 30

    static func resolve(mode: PerformanceMode, onBattery: Bool, batteryPercent: Int?, lowPower: Bool,
                        thermal: ProcessInfo.ThermalState, settings: AppSettings) -> PerformanceProfile {
        switch mode {
        case .performance:
            return .full
        case .balanced:
            return balanced(settings)
        case .batterySaver:
            return batterySaver(settings, onBattery: onBattery, label: "Battery Saver")
        case .automatic:
            let thermalHot = thermal == .serious || thermal == .critical
            let lowBattery = onBattery && (batteryPercent ?? 100) <= lowBatteryThreshold
            if lowBattery || lowPower || thermalHot {
                return batterySaver(settings, onBattery: onBattery, label: "Automatic (Battery Saver)")
            }
            if onBattery || thermal == .fair {
                var p = balanced(settings)
                p.label = "Automatic (Balanced)"
                return p
            }
            var p = PerformanceProfile.full
            p.label = "Automatic (Performance)"
            return p
        }
    }

    private static func balanced(_ settings: AppSettings) -> PerformanceProfile {
        PerformanceProfile(maxFrameRate: max(1, settings.balancedFrameRate), allowPixelEffects: true,
                           allowMotion: true, renderScale: 1, pausePlayback: false, label: "Balanced")
    }

    private static func batterySaver(_ settings: AppSettings, onBattery: Bool, label: String) -> PerformanceProfile {
        PerformanceProfile(maxFrameRate: max(1, settings.batteryFrameRate), allowPixelEffects: false,
                           allowMotion: false, renderScale: 0.75,
                           pausePlayback: settings.pauseLiveOnBattery && onBattery, label: label)
    }
}

@MainActor
final class PerformanceManager: ObservableObject {
    @Published private(set) var profile: PerformanceProfile = .full
    @Published private(set) var onBattery: Bool = false
    @Published private(set) var lowPowerMode: Bool = false
    @Published private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    @Published private(set) var batteryPercent: Int?
    var onProfileChange: ((PerformanceProfile) -> Void)?

    private let settings: SettingsManager
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private var powerContext: Unmanaged<PowerCallbackBox>?

    // CPU sampling state
    private var lastCPUTime: Double?
    private var lastWallTime: Double?

    init(settings: SettingsManager) {
        self.settings = settings
        readSystemState()
        profile = computeProfile()

        settings.$settings
            .map { s in [s.performanceMode.rawValue, "\(s.batteryFrameRate)", "\(s.balancedFrameRate)", "\(s.pauseLiveOnBattery)"] }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                // $settings emits in willSet; recompute on the next run-loop turn to see the new value.
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)

        let nc = NotificationCenter.default
        let powerObs = nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let thermalObs = nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        observers = [powerObs, thermalObs]
        installPowerSource()
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        if let src = powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode)
            CFRunLoopSourceInvalidate(src)
        }
        powerContext?.release()
    }

    var statusText: String {
        var parts: [String] = [profile.label]
        if let fps = profile.maxFrameRate { parts.append("\(fps) fps cap") }
        if profile.pausePlayback { parts.append("paused") }
        parts.append(onBattery ? (batteryPercent.map { "on battery (\($0)%)" } ?? "on battery") : "plugged in")
        if lowPowerMode { parts.append("Low Power Mode") }
        switch thermalState {
        case .fair: parts.append("thermal: fair")
        case .serious: parts.append("thermal: serious")
        case .critical: parts.append("thermal: critical")
        default: break
        }
        return parts.joined(separator: " · ")
    }

    func refresh() {
        readSystemState()
        let new = computeProfile()
        if new != profile {
            profile = new
            onProfileChange?(new)
        }
    }

    private func computeProfile() -> PerformanceProfile {
        PerformanceProfileResolver.resolve(mode: settings.settings.performanceMode, onBattery: onBattery,
                                           batteryPercent: batteryPercent, lowPower: lowPowerMode,
                                           thermal: thermalState, settings: settings.settings)
    }

    // MARK: System state

    private func readSystemState() {
        let info = ProcessInfo.processInfo
        let lp = info.isLowPowerModeEnabled
        if lp != lowPowerMode { lowPowerMode = lp }
        let th = info.thermalState
        if th != thermalState { thermalState = th }
        let power = Self.readPowerSource()
        if power.onBattery != onBattery { onBattery = power.onBattery }
        if power.percent != batteryPercent { batteryPercent = power.percent }
    }

    private static func readPowerSource() -> (onBattery: Bool, percent: Int?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (false, nil) }
        var onBattery = false
        if let type = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String? {
            onBattery = (type == kIOPSBatteryPowerValue)
        }
        var percent: Int?
        if let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
                if let cur = desc[kIOPSCurrentCapacityKey] as? Int, let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 {
                    percent = Int((Double(cur) / Double(maxCap) * 100).rounded())
                    break
                }
            }
        }
        return (onBattery, percent)
    }

    private func installPowerSource() {
        let box = PowerCallbackBox(owner: self)
        let retained = Unmanaged.passRetained(box)
        let callback: IOPowerSourceCallbackType = { context in
            guard let context = context else { return }
            let b = Unmanaged<PowerCallbackBox>.fromOpaque(context).takeUnretainedValue()
            // The owner is weak; the box lives until the source is removed in deinit.
            Task { @MainActor in
                b.owner?.powerSourceChanged()
            }
        }
        guard let src = IOPSNotificationCreateRunLoopSource(callback, retained.toOpaque())?.takeRetainedValue() else {
            retained.release()
            return
        }
        powerContext = retained
        powerSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    }

    fileprivate func powerSourceChanged() {
        refresh()
    }

    // MARK: Resource sampling

    /// Process CPU % (delta since last call, 100 = one full core) and resident memory.
    func sampleResources() -> ResourceUsage {
        let cpuNow = Self.processCPUSeconds()
        let wallNow = ProcessInfo.processInfo.systemUptime
        var cpu = 0.0
        if let lc = lastCPUTime, let lw = lastWallTime, wallNow > lw {
            cpu = max(0, (cpuNow - lc) / (wallNow - lw) * 100)
        }
        lastCPUTime = cpuNow
        lastWallTime = wallNow
        return ResourceUsage(cpuPercent: cpu, residentMB: Self.residentMegabytes())
    }

    private static func processCPUSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
        let sys = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
        return user + sys
    }

    private static func residentMegabytes() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), raw, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1_048_576
    }
}

/// Weak bridge handed to the IOKit C callback so the callback never owns the manager.
private final class PowerCallbackBox {
    weak var owner: PerformanceManager?
    init(owner: PerformanceManager) { self.owner = owner }
}
