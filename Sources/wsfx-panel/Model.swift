import Combine
import Foundation
import WSCore

/// Reads and writes the settings file and rereads the run log once a second.
final class Model: ObservableObject {
    /// Values of the settings the panel lists, by key.
    @Published var numbers: [String: Double] = [:]
    @Published var toggles: [String: Bool] = [:]
    @Published var choices: [String: String] = [:]
    @Published var curves: [String: [Double]] = [:]
    @Published var style = SwitchStyle.slide
    /// The timing curve of the style chosen.
    var curve: [Double] {
        get { curves[style.curveKey] ?? style.curveFallback }
        set { curves[style.curveKey] = newValue }
    }
    @Published var wallpaper: String?
    @Published var switches: [SwitchTimeline] = []
    @Published var error: String?
    private var original: [String: Any] = [:]
    private var logStamp: Date?

    init() {
        load()
        original = changes
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private var changes: [String: Any] {
        // Two decimals, written as decimals so the file reads 0.1 rather than 0.1000000000000000055.
        var out: [String: Any] = [:]
        for (key, curve) in curves { out[key] = curve.map { NSDecimalNumber(string: String(format: "%.2f", $0)) } }
        for item in ChoiceSetting.all { out[item.key] = choices[item.key] ?? item.fallback }
        for item in NumberSetting.all { out[item.key] = Int(numbers[item.key] ?? item.fallback) }
        for item in ToggleSetting.all { out[item.key] = toggles[item.key] ?? item.fallback ? 1 : 0 }
        out[SwitchStyle.key] = style.rawValue
        if let wallpaper { out["wallpaperImage"] = wallpaper }
        return out
    }

    func load() {
        let settings = PeekSettings.load()
        numbers = Dictionary(uniqueKeysWithValues: NumberSetting.all.map { ($0.key, settings[$0]) })
        toggles = Dictionary(uniqueKeysWithValues: ToggleSetting.all.map { ($0.key, settings[$0]) })
        curves = Dictionary(uniqueKeysWithValues: SwitchStyle.allCases.map {
            ($0.curveKey, settings.curve($0.curveKey, fallback: $0.curveFallback))
        })
        choices = Dictionary(uniqueKeysWithValues: ChoiceSetting.all.map { ($0.key, settings[$0]) })
        wallpaper = settings.wallpaperPath
        style = settings.switchStyle
    }

    func save() { write(changes) }

    func restore() {
        write(original)
        load()
    }

    private func write(_ values: [String: Any]) {
        do {
            error = try PeekSettings.save(values) ? nil : "peek.json is not valid JSON; nothing was written"
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func refresh() {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: FlightLog.url.path))?[.modificationDate] as? Date
        guard stamp != logStamp, let handle = try? FileHandle(forReadingFrom: FlightLog.url) else { return }
        logStamp = stamp
        defer { try? handle.close() }
        // The tail is plenty for the last few dozen switches.
        let end = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: end > 60_000 ? end - 60_000 : 0)
        let text = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        switches = Array(SwitchTimeline.parse(text).suffix(30).reversed())
    }
}
