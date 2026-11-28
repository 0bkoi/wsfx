/// During one switch a window should cross the screen edge at most once: a departing
/// window leaves, an arriving one appears. A second crossing is a visible flash.
public struct BounceDetector {
    private var visible: [UInt32: Bool] = [:]
    private var crossings: [UInt32: Int] = [:]
    public init() {}

    /// True when this observation is a crossing that should not have happened.
    public mutating func observe(_ id: UInt32, visible now: Bool) -> Bool {
        defer { visible[id] = now }
        guard let before = visible[id], before != now else { return false }
        crossings[id, default: 0] += 1
        return crossings[id]! > 1
    }
}
