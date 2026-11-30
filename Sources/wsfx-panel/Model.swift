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
    private var edits = PanelEdits()
    private var logStamp: Date?

    init() {
        load()
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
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

    func save(_ key: String, _ value: Any) {
        write { try edits.save(key, value: value) }
    }

    func saveCurve() {
        // Two decimals, written as decimals so the file reads 0.1 rather than 0.1000000000000000055.
        save(style.curveKey, curve.map { NSDecimalNumber(string: String(format: "%.2f", $0)) })
    }

    func undo() {
        write { try edits.undo() }
        load()
    }

    private func write(_ change: () throws -> Bool) {
        do {
            error = try change() ? nil : "peek.json is not valid JSON; nothing was written"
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
