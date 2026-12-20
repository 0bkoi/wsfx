import CoreGraphics
import Foundation

/// A displacement measured in grid cells from the start of one physical stroke.
public struct GridDrag {
    public let session: UInt64
    public enum Phase: String { case move, end, cancel }
    public let phase: Phase
    public let dx: Double
    public let dy: Double

    public init?(_ message: String) {
        let fields = message.split(separator: " ")
        guard fields.count == 4, let id = UInt64(fields[0]),
              let phase = Phase(rawValue: String(fields[1])),
              let x = Double(fields[2]), let y = Double(fields[3]),
              x.isFinite, y.isFinite else { return nil }
        session = id
        self.phase = phase
        dx = x
        dy = y
    }

    /// The neighbour this stroke asks for once it is half a cell long. Nil while it is
    /// shorter, or too diagonal to tell.
    public var step: Direction? {
        let (x, y) = (abs(dx), abs(dy))
        if x >= 0.5, x > y * 1.2 { return dx > 0 ? .right : .left }
        if y >= 0.5, y > x * 1.2 { return dy > 0 ? .down : .up }
        return nil
    }

    public func position(from origin: Int, grid: Grid, count: Int) -> (x: Double, y: Double, target: Int)? {
        let n = min(count, grid.cols * grid.rows)
        guard grid.cols > 0, grid.rows > 0, origin >= 0, origin < n else { return nil }
        let col = origin % grid.cols, row = origin / grid.cols
        let y = min(Double((n - 1) / grid.cols), max(0, Double(row) + dy))
        let r = Int(y.rounded())
        let last = min(grid.cols - 1, n - 1 - r * grid.cols)
        let x = min(Double(last), max(0, Double(col) + dx))
        return (x, y, r * grid.cols + Int(x.rounded()))
    }
}

/// Where the desktop's camera is while fingers drag it, in columns and rows.
public struct DragCamera {
    /// How long the picture takes to catch up with fingers that moved before it was up.
    public static let catchUp = 0.12
    private let origin: CGPoint
    /// 1 follows the fingers fully, less only leans their way.
    private let follow: Double
    private var gap = CGPoint.zero
    private var since = 0.0
    public var fingers: CGPoint

    public init(origin: CGPoint, follow: Double) {
        self.origin = origin; self.follow = follow
        fingers = origin
    }

    private var goal: CGPoint {
        CGPoint(x: origin.x + (fingers.x - origin.x) * follow, y: origin.y + (fingers.y - origin.y) * follow)
    }

    /// The picture is now up and shows `shown`; go on from there instead of jumping.
    public mutating func pickUp(from shown: CGPoint, at time: Double) {
        gap = CGPoint(x: shown.x - goal.x, y: shown.y - goal.y)
        since = time
    }

    public func position(at time: Double) -> CGPoint {
        let left = min(max(1 - (time - since) / Self.catchUp, 0), 1)
        return CGPoint(x: goal.x + gap.x * left, y: goal.y + gap.y * left)
    }
}
