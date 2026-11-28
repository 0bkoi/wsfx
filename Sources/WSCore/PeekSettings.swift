import Foundation
import CoreFoundation

public struct PeekSettings {
    private let values: [String: Any]

    init(values: [String: Any]) { self.values = values }

    public static func load() -> Self {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/wsfx/peek.json")
        let values = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        return Self(values: defaults.merging(values as? [String: Any] ?? [:]) { $1 })
    }

    /// Without these the slide is off, so a fresh install gets them without a file.
    private static let defaults: [String: Any] = ["transitionMs": 160, "windowSlideMs": 260]

    /// The workspace grid: Rift's workspaces read row by row. 5 by 5 unless set.
    public var grid: Grid {
        let side = { (key: String) in self[key].map { Int(min(10, max(1, $0))) } ?? 5 }
        return Grid(cols: side("gridColumns"), rows: side("gridRows"))
    }

    /// The file's JSON with `changes` applied and every other key kept. Nil if the
    /// current contents are not a JSON object, so a half-edited file is not overwritten.
    public static func updated(_ data: Data?, changes: [String: Any]) -> Data? {
        var values: [String: Any] = [:]
        if let data {
            guard let old = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            values = old
        }
        values.merge(changes) { _, new in new }
        return try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])
    }

    private func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    public subscript(key: String) -> Double? { number(values[key]) }

    /// Whether adjacent switches are drawn by the window slide.
    public var windowSlideEnabled: Bool {
        guard self[.slide], let ms = self["transitionMs"], (40...500).contains(ms) else { return false }
        return (self["windowSlideMs"] ?? 0) > 0
    }

    /// The value kept within the setting's range, or its default.
    public subscript(item: NumberSetting) -> Double {
        self[item.key].map { min(item.range.upperBound, max(item.range.lowerBound, $0)) } ?? item.fallback
    }

    public subscript(item: ToggleSetting) -> Bool { self[item.key].map { $0 == 1 } ?? item.fallback }

    /// Control points `[x1, y1, x2, y2]` of a cubic bezier timing curve.
    public func curve(_ key: String, fallback: [Double]) -> [Double] {
        guard let array = values[key] as? [Any], array.count == 4 else { return fallback }
        let p = array.compactMap { number($0) }
        guard p.count == 4, (0...1).contains(p[0]), (0...1).contains(p[2]),
              (-3...3).contains(p[1]), (-3...3).contains(p[3]) else { return fallback }
        return p
    }
}
