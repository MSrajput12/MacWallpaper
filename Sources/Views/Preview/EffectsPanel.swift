import SwiftUI

/// Blur, speed, motion, colour and scaling controls. Edits are previewed live by the owner.
struct EffectsPanel: View {
    @Binding var effects: EffectSettings
    let item: WallpaperItem?

    @EnvironmentObject private var library: LibraryStore
    @State private var generating = false
    @State private var parallaxError: String?

    private var isVideo: Bool { item?.kind == .video }
    private var hasLayer: Bool { item?.parallaxLayerFileName != nil && item.map { library.paths.layerURL(for: $0) != nil } == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("Blur") {
                LabeledSlider(title: "Amount", value: $effects.blur, range: 0...1) { "\(Int(($0 * 100).rounded()))%" }
            }
            if isVideo { speedGroup }
            motionGroup
            group("Appearance") {
                LabeledSlider(title: "Brightness", value: $effects.brightness, range: -0.5...0.5) { String(format: "%+.0f%%", $0 * 100) }
                LabeledSlider(title: "Contrast", value: $effects.contrast, range: 0.5...1.5) { String(format: "%.0f%%", $0 * 100) }
                LabeledSlider(title: "Saturation", value: $effects.saturation, range: 0...2) { String(format: "%.0f%%", $0 * 100) }
                Picker("Scaling", selection: $effects.scaling) {
                    ForEach(ScalingMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if isVideo && effects.scaling == .original {
                    Text("Videos use Fit for Original Aspect.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if isVideo, item?.hasAudio == true {
                group("Audio") {
                    Toggle("Play audio (off by default)", isOn: $effects.audioEnabled)
                    if effects.audioEnabled { LabeledSlider(title: "Volume", value: $effects.volume, range: 0...1) { "\(Int($0 * 100))%" } }
                }
            }
            Button("Reset Effects") {
                var e = EffectSettings(); e.scaling = effects.scaling; effects = e
            }
        }
    }

    private var speedGroup: some View {
        group("Playback Speed") {
            HStack(spacing: 6) {
                ForEach(EffectSettings.speedPresets, id: \.self) { s in
                    Button(speedLabel(s)) { effects.playbackSpeed = s }
                        .buttonStyle(.bordered)
                        .tint(abs(effects.playbackSpeed - s) < 0.001 ? .accentColor : .secondary)
                        .controlSize(.small)
                }
            }
            LabeledSlider(title: "Custom", value: $effects.playbackSpeed, range: 0.25...2) { String(format: "%.2f×", $0) }
        }
    }

    private func speedLabel(_ s: Double) -> String { s == s.rounded() ? "\(Int(s))×" : String(format: "%g×", s) }

    private var motionGroup: some View {
        group("Motion") {
            Toggle("Enable motion", isOn: $effects.motion.enabled)
            if effects.motion.enabled {
                ForEach(MotionStyle.allCases.filter { !($0 == .parallax && isVideo) }) { style in
                    Toggle(style.title, isOn: styleBinding(style))
                        .disabled(style == .parallax && !hasLayer)
                }
                if !isVideo {
                    if hasLayer {
                        Text("Parallax uses the separated foreground layer.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("A flat image has no depth information. Generate a foreground layer (subject detection) to enable Parallax.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button(generating ? "Generating…" : "Generate Depth Layers") { generate() }.disabled(generating || item == nil)
                    }
                } else {
                    Text("Parallax needs layered images, so it is not offered for video.").font(.caption).foregroundStyle(.secondary)
                }
                if let e = parallaxError { Text(e).font(.caption).foregroundStyle(.orange) }
                LabeledSlider(title: "Intensity", value: $effects.motion.intensity, range: 0...1) { "\(Int($0 * 100))%" }
                LabeledSlider(title: "Speed", value: $effects.motion.speed, range: 0...1) { "\(Int($0 * 100))%" }
            }
        }
    }

    private func styleBinding(_ s: MotionStyle) -> Binding<Bool> {
        Binding(get: { effects.motion.styles.contains(s) },
                set: { on in if on { effects.motion.styles.insert(s) } else { effects.motion.styles.remove(s) } })
    }

    private func generate() {
        guard let item else { return }
        generating = true; parallaxError = nil
        let paths = library.paths
        Task {
            do {
                let name = try await ParallaxLayerBuilder.generate(for: item, paths: paths)
                library.update(item.id) { $0.parallaxLayerFileName = name }
            } catch { parallaxError = error.localizedDescription }
            generating = false
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}
