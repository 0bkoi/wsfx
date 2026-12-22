import Foundation
import CoreFoundation

public struct PeekSettings {
    private let values: [String: Any]

    init(values: [String: Any]) { self.values = values }

    public static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/wsfx/peek.json")
    /// Posted after the file is written, so wsfx-peek applies it without waiting for a switch.
    public static let changed = "io.github.0bkoi.wsfx.settings.changed"

    /// Where each setting sits in the file, as group and name. The programs use the keys on
    /// the left, which are also how files written before the groups spell them.
    private static let places: [String: (group: String, name: String)] = [
        "gridColumns": ("grid", "columns"), "gridRows": ("grid", "rows"),
        "slideEnabled": ("slide", "enabled"), "slideEffect": ("slide", "effect"), "windowSlideMs": ("slide", "durationMs"), "slideCurve": ("slide", "curve"),
        "dissolveMs": ("dissolve", "durationMs"), "dissolveCurve": ("dissolve", "curve"),
        "blindsMs": ("blinds", "durationMs"), "blindsCurve": ("blinds", "curve"),
        "blindsSlats": ("blinds", "slats"), "blindsDirection": ("blinds", "direction"),
        "coverMs": ("cover", "durationMs"), "coverCurve": ("cover", "curve"),
        "circleMs": ("circle", "durationMs"), "circleCurve": ("circle", "curve"), "circleOrigin": ("circle", "origin"),
        "cubeMs": ("cube", "durationMs"), "cubeCurve": ("cube", "curve"),
        "slideGapPoints": ("slide", "gapPoints"), "dragFollowPercent": ("slide", "dragFollowPercent"),
        "switchLeadMs": ("slide", "switchLeadMs"), "startFromOldCapture": ("slide", "startFromOldCapture"),
        "transitionMs": ("slide", "transitionMs"), "transitionDistance": ("slide", "transitionDistance"),
        "swipeMode": ("swipe", "mode"),
        "peekEnabled": ("overview", "enabled"), "peekWallpaper": ("overview", "wallpaper"),
        "speed": ("overview", "highlightSpeed"),
        "dampingRatio": ("overview", "highlightDamping"), "edgeBumpPoints": ("overview", "edgeBumpPoints"),
        "edgeBumpMs": ("overview", "edgeBumpMs"), "edgePeak": ("overview", "edgePeak"),
        "wallpaperEnabled": ("wallpaper", "enabled"), "wallpaperImage": ("wallpaper", "image"), "parallaxEnabled": ("wallpaper", "parallax"),
        "wallpaperZoomPercent": ("wallpaper", "zoomPercent"), "wallpaperPauseOnBattery": ("wallpaper", "pauseOnBattery"),
        "wallpaperParticles": ("wallpaper", "particles"), "wallpaperParticleAmount": ("wallpaper", "particleAmount"),
        "wallpaperParticleRate": ("wallpaper", "particleRate"),
        "accentColor": ("colors", "accent"), "backgroundColor": ("colors", "background"),
        "panelOpacity": ("panel", "opacity"), "panelBlur": ("panel", "blur"),
        "recordWindowMoves": ("debug", "recordWindowMoves"),
    ]

    /// The file's JSON by flat key. A grouped value wins over an old ungrouped one.
    static func flattened(_ file: [String: Any]) -> [String: Any] {
        var values = file
        for (key, place) in places {
            if let value = (file[place.group] as? [String: Any])?[place.name] { values[key] = value }
        }
        return values
    }

    public static func load() -> Self {
        Self(values: defaults.merging(stored(at: url)) { $1 })
    }

    /// Writes `changes`, given by flat key, drops the keys in `removing`, and tells
    /// wsfx-peek. False if the file holds something else than a JSON object and was left alone.
    @discardableResult
    public static func save(_ changes: [String: Any], removing: Set<String> = [], to url: URL = Self.url) throws -> Bool {
        guard let data = updated(try? Data(contentsOf: url), changes: changes, removing: removing) else { return false }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        if url == Self.url {
            DistributedNotificationCenter.default().postNotificationName(
                .init(changed), object: nil, userInfo: nil, deliverImmediately: true)
        }
        return true
    }

    /// What the file itself holds, by flat key, without defaults.
    static func stored(at url: URL) -> [String: Any] {
        let file = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        return flattened(file as? [String: Any] ?? [:])
    }

    /// The wallpaper to show. Earlier versions kept its path in a file of its own.
    public var wallpaperPath: String? {
        let old = Self.url.deletingLastPathComponent().appendingPathComponent("wallpaper")
        let path = values["wallpaperImage"] as? String
            ?? (try? String(contentsOf: old, encoding: .utf8))?.trimmingCharacters(in: .newlines)
        return path.flatMap { $0.isEmpty ? nil : ($0 as NSString).expandingTildeInPath }
    }

    /// Without these the slide is off, so a fresh install gets them without a file.
    private static let defaults: [String: Any] = ["transitionMs": 160, "windowSlideMs": 260]

    /// The workspace grid: Rift's workspaces read row by row. 5 by 5 unless set.
    public var grid: Grid {
        let side = { (key: String) in self[key].map { Int(min(10, max(1, $0))) } ?? 5 }
        return Grid(cols: side("gridColumns"), rows: side("gridRows"))
    }

    /// The file's JSON with `changes` applied, every setting in its group and unknown keys
    /// kept. Nil if the current contents are not a JSON object, so a half-edited file is not
    /// overwritten.
    public static func updated(_ data: Data?, changes: [String: Any], removing: Set<String> = []) -> Data? {
        var file: [String: Any] = [:]
        if let data {
            guard let old = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            file = old
        }
        for key in removing {
            file[key] = nil
            guard let place = places[key], var group = file[place.group] as? [String: Any] else { continue }
            group[place.name] = nil
            file[place.group] = group.isEmpty ? nil : group
        }
        let values = flattened(file).merging(changes) { _, new in new }
        for (key, place) in places {
            guard let value = values[key] else { continue }
            var group = file[place.group] as? [String: Any] ?? [:]
            group[place.name] = value
            file[place.group] = group
            file[key] = nil
        }
        return try? JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    public subscript(key: String) -> Double? { number(values[key]) }

    func color(_ key: String) -> RGB? { (values[key] as? String).flatMap(RGB.init) }

    /// Whether adjacent switches are drawn by the window slide.
    public var windowSlideEnabled: Bool {
        guard self[.slide], let ms = self["transitionMs"], (40...500).contains(ms) else { return false }
        return (self["windowSlideMs"] ?? 0) > 0
    }

    /// How a switch is drawn; the grid slide unless set.
    public var switchStyle: SwitchStyle { (values[SwitchStyle.key] as? String).flatMap(SwitchStyle.init) ?? .slide }

    public subscript(item: ChoiceSetting) -> String {
        let value = values[item.key] as? String
        return item.options.contains { $0.value == value } ? value! : item.fallback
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
