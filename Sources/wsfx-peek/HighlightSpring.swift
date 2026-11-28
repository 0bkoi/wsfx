import Foundation
import WSCore

struct HighlightSpring {
    var speed: Double
    var dampingRatio: Double

    private static let defaults = HighlightSpring(speed: 1.45, dampingRatio: 0.78)
    static func load() -> HighlightSpring {
        let values = PeekSettings.load()
        var settings = defaults
        if let speed = values["speed"], (0.25...4).contains(speed) { settings.speed = speed }
        if let ratio = values["dampingRatio"], (0.35...1.5).contains(ratio) { settings.dampingRatio = ratio }
        return settings
    }
}
