import SwiftUI
import WSCore

struct Controls: View {
    @ObservedObject var model: Model
    private let presets: [(String, [Double])] = [
        ("menu_decel", [0.1, 1, 0, 1]), ("emphasizedDecel", [0.05, 0.7, 0.1, 1]),
        ("default", SlideCurve.fallback), ("linear", [0, 0, 1, 1]),
    ]

    private func slider(_ item: NumberSetting) -> some View {
        let value = Binding(get: { model.numbers[item.key] ?? item.fallback }, set: { model.numbers[item.key] = $0 })
        return VStack(alignment: .leading, spacing: 2) {
            HStack { Text(item.title); Spacer(); Text("\(Int(value.wrappedValue)) \(item.unit)").monospacedDigit() }
            Slider(value: value, in: item.range) { editing in if !editing { model.save() } }
        }
    }

    private func toggle(_ item: ToggleSetting) -> some View {
        Toggle(item.title, isOn: Binding(get: { model.toggles[item.key] ?? item.fallback },
                                         set: { model.toggles[item.key] = $0; model.save() }))
    }

    @State private var looks = CommandLine.arguments.contains("--looks")

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ToggleSetting.features, id: \.key) { toggle($0) }
            Divider()
            ForEach(NumberSetting.panel, id: \.key) { slider($0) }
            Text("Curve (time →, distance ↑)")
            CurveEditor(model: model)
            Text(model.curve.map { String(format: "%.2f", $0) }.joined(separator: ", ")).monospacedDigit()
            Text("Covered at 30/60/90/180ms: " + [30.0, 60, 90, 180].map {
                "\(Int((Motion.progress(min(1, $0 / (model.numbers[NumberSetting.slideMs.key] ?? NumberSetting.slideMs.fallback)), model.curve) * 100).rounded()))%"
            }.joined(separator: " ")).font(.caption).monospacedDigit()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                ForEach(presets, id: \.0) { preset in
                    Button(preset.0) { model.curve = preset.1; model.save() }
                }
            }
            ForEach(ToggleSetting.panel, id: \.key) { toggle($0) }
            Button { looks.toggle() } label: {
                Label("Panel looks", systemImage: looks ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.borderless)
            if looks { ForEach(NumberSetting.appearance, id: \.key) { slider($0) } }
            Button("Revert to when opened") { model.restore() }
            if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .frame(width: 260)
        .padding(16)
    }
}
