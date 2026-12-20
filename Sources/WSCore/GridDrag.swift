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
