import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WSCore

/// The settings, in one foldable section for each part of wsfx.
struct Controls: View {
    @ObservedObject var model: Model
    private let presets: [(String, [Double])] = [
        ("menu_decel", [0.1, 1, 0, 1]), ("emphasizedDecel", [0.05, 0.7, 0.1, 1]),
        ("ease", [0.4, 0, 0.2, 1]), ("linear", [0, 0, 1, 1]),
    ]

    /// Titles of the unfolded sections, remembered between openings.
    @State private var open: Set<String> = Set(
        (UserDefaults.standard.stringArray(forKey: "openSections") ?? ["Slide"])
            + (CommandLine.arguments.contains("--looks") ? ["Panel"] : []))

    private func slider(_ item: NumberSetting) -> some View {
        let value = Binding(get: { model.numbers[item.key] ?? item.fallback }, set: { model.numbers[item.key] = $0 })
        return VStack(alignment: .leading, spacing: 2) {
            HStack { Text(item.title); Spacer(); Text("\(Int(value.wrappedValue)) \(item.unit)").monospacedDigit() }
            Slider(value: value, in: item.range) { editing in if !editing { model.save(item.key, Int(value.wrappedValue)) } }
        }
    }

    private func isOn(_ item: ToggleSetting) -> Binding<Bool> {
        Binding(get: { model.toggles[item.key] ?? item.fallback }, set: { model.toggles[item.key] = $0; model.save(item.key, $0 ? 1 : 0) })
    }

    private func choice(_ item: ChoiceSetting) -> some View {
        let value = Binding(get: { model.choices[item.key] ?? item.fallback },
                            set: { model.choices[item.key] = $0; model.save(item.key, $0) })
        return Picker(item.title, selection: value) {
            ForEach(item.options, id: \.value) { Text($0.title).tag($0.value) }
        }
    }

    /// A header that folds its content away; `enabled` puts the part's on/off switch beside it.
    private func section<Content: View>(_ title: String, enabled: ToggleSetting? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        let unfolded = open.contains(title)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    if unfolded { open.remove(title) } else { open.insert(title) }
                    UserDefaults.standard.set(Array(open), forKey: "openSections")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: unfolded ? "chevron.down" : "chevron.right").frame(width: 12)
                        Text(title).fontWeight(.semibold)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let enabled {
                    Toggle(enabled.title, isOn: isOn(enabled)).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
            }
            if unfolded { content() }
            Divider()
        }
    }

    private var curve: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Curve (time →, distance ↑)")
            CurveEditor(model: model)
            Text(model.curve.map { String(format: "%.2f", $0) }.joined(separator: ", ")).monospacedDigit()
            Text("Covered at 30/60/90/180ms: " + [30.0, 60, 90, 180].map {
                "\(Int((Motion.progress(min(1, $0 / (model.numbers[model.style.duration.key] ?? model.style.duration.fallback)), model.curve) * 100).rounded()))%"
            }.joined(separator: " ")).font(.caption).monospacedDigit()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                ForEach(presets, id: \.0) { preset in
                    Button(preset.0) { model.curve = preset.1; model.saveCurve() }
                }
            }
        }
    }

    private func chooseWallpaper() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.image, .movie]
        dialog.directoryURL = model.wallpaper.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
        dialog.level = .modalPanel   // above the floating settings panel
        NSApp.activate(ignoringOtherApps: true)
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        model.wallpaper = url.path
        model.save("wallpaperImage", url.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("Slide", enabled: .slide) {
                Picker("Effect", selection: Binding(get: { model.style }, set: { model.style = $0; model.save(SwitchStyle.key, $0.rawValue) })) {
                    ForEach(SwitchStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                slider(model.style.duration)
                ForEach(model.style.numbers, id: \.key) { slider($0) }
                ForEach(model.style.choices, id: \.key) { choice($0) }
                Divider()
                slider(.switchLead)
                Toggle(ToggleSetting.startFromOldCapture.title, isOn: isOn(.startFromOldCapture))
                curve
            }
            section("Command + four fingers") {
                choice(.swipeMode)
            }
            section("Overview map", enabled: .peek) {
                Text("The grid shown briefly on each switch.").font(.caption).foregroundStyle(.secondary)
                Toggle(ToggleSetting.peekWallpaper.title, isOn: isOn(.peekWallpaper))
                    .disabled(!(model.toggles[ToggleSetting.peek.key] ?? ToggleSetting.peek.fallback))
            }
            section("Wallpaper", enabled: .wallpaper) {
                let own = model.toggles[ToggleSetting.wallpaper.key] ?? ToggleSetting.wallpaper.fallback
                if !own {
                    Text("Off: your macOS wallpaper stays, without parallax.").font(.caption).foregroundStyle(.secondary)
                }
                Group {
                HStack {
                    Text(model.wallpaper.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "No picture")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Choose…") { chooseWallpaper() }
                }
                Toggle("Parallax", isOn: isOn(.parallax))
                slider(.wallpaperZoom)
                choice(.particles)
                let particles = model.choices[ChoiceSetting.particles.key] ?? ChoiceSetting.particles.fallback
                if particles != ParticleStyle.off.rawValue {
                    slider(.particleAmount)
                    slider(.particleRate)
                }
                if particles != ParticleStyle.off.rawValue || model.wallpaper.map(WallpaperPlayback.isVideo) == true {
                    Toggle(ToggleSetting.pauseOnBattery.title, isOn: isOn(.pauseOnBattery))
                }
                }
                .disabled(!own)
            }
            section("Panel") {
                ForEach(NumberSetting.appearance, id: \.key) { slider($0) }
            }
            section("Diagnostics") {
                Toggle(ToggleSetting.recordWindowMoves.title, isOn: isOn(.recordWindowMoves))
            }
            Button("Undo changes since opening") { model.undo() }
            if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .frame(width: 260)
        .padding(16)
    }
}
