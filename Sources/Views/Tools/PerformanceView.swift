import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject private var performance: PerformanceManager
    @EnvironmentObject private var settings: SettingsManager
    @State private var usage: ResourceUsage?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        let s = settings.settings
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Performance").font(.title2.weight(.semibold))
                Picker("Mode", selection: Binding(get: { s.performanceMode }, set: { m in settings.update { $0.performanceMode = m } })) {
                    ForEach(PerformanceMode.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Text(s.performanceMode.summary).font(.callout).foregroundStyle(.secondary)
                GroupBox("Current state") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(performance.statusText)
                        if let u = usage { Text(String(format: "MacWallpaper: CPU %.1f%% · memory %.0f MB", u.cpuPercent, u.residentMB)).font(.caption).foregroundStyle(.secondary) }
                    }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("Limits") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Balanced frame rate", selection: Binding(get: { s.balancedFrameRate }, set: { v in settings.update { $0.balancedFrameRate = v } })) {
                            ForEach([24, 30, 45, 60], id: \.self) { Text("\($0) fps").tag($0) }
                        }
                        Picker("Battery Saver frame rate", selection: Binding(get: { s.batteryFrameRate }, set: { v in settings.update { $0.batteryFrameRate = v } })) {
                            ForEach([10, 15, 24, 30], id: \.self) { Text("\($0) fps").tag($0) }
                        }
                        Toggle("Pause live wallpapers on battery", isOn: Binding(get: { s.pauseLiveOnBattery }, set: { v in settings.update { $0.pauseLiveOnBattery = v } }))
                        Toggle("Pause when a full-screen app is active", isOn: Binding(get: { s.pauseWhenFullscreenAppActive }, set: { v in settings.update { $0.pauseWhenFullscreenAppActive = v } }))
                        Toggle("Pause when the desktop is covered", isOn: Binding(get: { s.reduceWhenObscured }, set: { v in settings.update { $0.reduceWhenObscured = v } }))
                        Toggle("Pause while the Mac sleeps", isOn: Binding(get: { s.pauseWhenSleeping }, set: { v in settings.update { $0.pauseWhenSleeping = v } }))
                    }.padding(6)
                }
                Text("Automatic mode picks Performance when plugged in and Battery Saver on battery, Low Power Mode or high thermal pressure. Actual CPU/battery impact depends on your Mac and the wallpaper; please measure on your hardware.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(Theme.contentPadding)
        }
        .onAppear { usage = performance.sampleResources() }
        .onReceive(timer) { _ in usage = performance.sampleResources() }
    }
}
