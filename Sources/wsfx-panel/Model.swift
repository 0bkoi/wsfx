import Combine
import Foundation
import WSCore

/// Reads and writes `peek.json` and rereads the run log once a second.
final class Model: ObservableObject {
    static let settingsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/wsfx/peek.json")

    /// Values of the settings the panel lists, by key.
    @Published var numbers: [String: Double] = [:]
    @Published var toggles: [String: Bool] = [:]
    @Published var curve = SlideCurve.fallback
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
        var out: [String: Any] = [SlideCurve.key: curve.map { NSDecimalNumber(string: String(format: "%.2f", $0)) }]
        for item in NumberSetting.panel + NumberSetting.appearance { out[item.key] = Int(numbers[item.key] ?? item.fallback) }
        for item in ToggleSetting.features + ToggleSetting.panel { out[item.key] = toggles[item.key] ?? item.fallback ? 1 : 0 }
        return out
    }

    func load() {
        let settings = PeekSettings.load()
        numbers = Dictionary(uniqueKeysWithValues: (NumberSetting.panel + NumberSetting.appearance).map { ($0.key, settings[$0]) })
        toggles = Dictionary(uniqueKeysWithValues: (ToggleSetting.features + ToggleSetting.panel).map { ($0.key, settings[$0]) })
        curve = settings.curve(SlideCurve.key, fallback: SlideCurve.fallback)
    }

    func save() { write(changes) }

    func restore() {
        write(original)
        load()
    }

    private func write(_ values: [String: Any]) {
        let old = try? Data(contentsOf: Model.settingsURL)
        guard let new = PeekSettings.updated(old, changes: values) else {
            error = "peek.json is not valid JSON; nothing was written"
            return
        }
        do { try new.write(to: Model.settingsURL, options: .atomic); error = nil }
        catch { self.error = error.localizedDescription }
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
