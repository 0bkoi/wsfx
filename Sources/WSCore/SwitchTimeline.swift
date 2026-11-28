import Foundation

/// One key press rebuilt from the run log. Times are milliseconds after the press.
public struct SwitchTimeline: Equatable, Identifiable {
    public enum Start: String { case cache, old, capture, turn, none }
    /// Log time of the key press, `MM-dd HH:mm:ss`.
    public var clock = ""
    public var id: Double = 0
    public var direction = ""
    /// Starting the client and reaching wsfx-peek.
    public var queued = 0
    /// Nil when this press was merged into a later switch, or is still waiting.
    public var riftStart: Int?
    public var riftEnd: Int?
    public var target: Int?
    public var ready = true
    /// A later press replaced this destination before Rift was asked.
    public var merged = false
    public var motion: Int?
    public var start = Start.none
    public var confirmed: Int?
    public var handoff: Int?
    /// `edge`, `skipped`, `dropped`, `NOT in place` or `FAILED`.
    public var problem: String?

    public var last: Int { [queued, riftEnd, motion, confirmed, handoff].compactMap { $0 }.max() ?? 0 }

    /// Presses in order.
    public static func parse(_ log: String) -> [SwitchTimeline] {
        var items: [SwitchTimeline] = []
        /// When wsfx-peek took each press, and its number, in the same order.
        var accepted: [Double] = []
        var numbers: [Int] = []
        func number(_ text: Substring, after key: String) -> Int? {
            guard let range = text.range(of: key) else { return nil }
            return Int(text[range.upperBound...].prefix { $0.isNumber })
        }

        for raw in log.split(separator: "\n") {
            // "MM-dd HH:mm:ss.SSS text"
            let parts = raw.split(separator: " ", maxSplits: 2)
            guard parts.count == 3 else { continue }
            let day = parts[0].split(separator: "-").compactMap { Double($0) }
            let clock = parts[1].split(separator: ":").compactMap { Double($0) }
            guard day.count == 2, clock.count == 3 else { continue }
            let time = (((day[0] * 31 + day[1]) * 24 + clock[0]) * 3600 + clock[1] * 60 + clock[2]) * 1000
            let text = parts[2]
            func at(_ index: Int) -> Int { Int((time - items[index].id).rounded()) }
            /// The latest press, if it is recent enough for this line to belong to it.
            func latest(within limit: Double) -> Int? {
                accepted.indices.last.flatMap { time - accepted[$0] < limit ? $0 : nil }
            }

            if text.hasPrefix("press #"), let waited = number(text, after: "waited "), let n = number(text, after: "#") {
                var item = SwitchTimeline()
                item.clock = "\(parts[0]) \(parts[1].prefix(8))"
                item.direction = String(text.split(separator: " ")[2])
                item.queued = waited
                item.id = time - Double(waited)
                items.append(item)
                accepted.append(time)
                numbers.append(n)
            } else if text.hasPrefix("rift -> "), let target = number(text, after: "rift -> "),
                      let took = number(text, after: "took "), !items.isEmpty {
                // Numbers restart with wsfx-peek, so the latest match is the right one.
                guard let n = number(text, after: "for #"), let i = numbers.lastIndex(of: n) else { continue }
                items[i].target = target
                items[i].riftEnd = at(i)
                items[i].riftStart = at(i) - took
                items[i].ready = !text.contains("NOT ready")
                if text.contains("FAILED") { items[i].problem = "FAILED" }
                for j in 0..<i where numbers[j] < n && items[j].riftStart == nil && items[j].problem != "edge"
                    && time - accepted[j] < 3000 { items[j].merged = true }
            } else if text.hasPrefix("edge #"), let n = number(text, after: "#"), let i = numbers.lastIndex(of: n) {
                items[i].problem = "edge"
            } else if text.hasPrefix("window slide") {
                let start: Start? = text.contains("started from cache, old ") ? .old
                    : text.contains("started from cache") ? .cache
                    : text.contains("outgoing capture ") && !text.contains("skipped") ? .capture
                    : text.contains("retarget") ? .turn : nil
                if let start, let i = latest(within: 2000) {
                    items[i].motion = at(i)
                    items[i].start = start
                } else if let i = latest(within: 3000) {
                    if text.contains("confirmed +") { items[i].confirmed = at(i) }
                    else if text.contains("handoff after") {
                        items[i].handoff = at(i)
                        if text.contains("NOT in place") { items[i].problem = "NOT in place" }
                    } else if text.contains("skipped") { items[i].problem = "skipped" }
                    else if text.contains("dropped") { items[i].problem = "dropped" }
                }
            }
        }
        return items
    }
}
