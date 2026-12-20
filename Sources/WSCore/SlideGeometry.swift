import CoreGraphics

/// Where the slide puts the workspaces' pages: side by side like the grid itself, `stride`
/// apart, in layer coordinates (y up). The camera is the position of the layer holding
/// them all; it shows a page by moving it back to the origin.
public struct SlideGeometry {
    public let grid: Grid
    public let stride: CGSize

    public init(grid: Grid, pageSize: CGSize, spacing: CGFloat) {
        self.grid = grid
        stride = CGSize(width: pageSize.width + spacing, height: pageSize.height + spacing)
    }

    public func page(_ index: Int) -> CGPoint {
        CGPoint(x: CGFloat(index % grid.cols) * stride.width, y: -CGFloat(index / grid.cols) * stride.height)
    }

    public func camera(_ index: Int) -> CGPoint {
        let page = page(index)
        return CGPoint(x: -page.x, y: -page.y)
    }

    /// The camera that shows a fractional column and row; the inverse of `gridPoint`.
    public func camera(at point: CGPoint) -> CGPoint {
        CGPoint(x: -point.x * stride.width, y: point.y * stride.height)
    }

    /// Column and row, fractional, that the camera shows at `camera`.
    public func gridPoint(_ camera: CGPoint) -> CGPoint {
        CGPoint(x: -camera.x / stride.width, y: camera.y / stride.height)
    }

    /// Workspaces the camera can see anywhere between two positions.
    public func visible(between a: CGPoint, _ b: CGPoint) -> Set<Int> {
        let p = gridPoint(a), q = gridPoint(b)
        func range(_ u: CGFloat, _ v: CGFloat, _ count: Int) -> ClosedRange<Int> {
            // A camera at rest is not exactly on a whole number.
            let low = max(0, Int(floor(min(u, v) + 0.001))), high = min(count - 1, Int(ceil(max(u, v) - 0.001)))
            return min(low, count - 1)...max(high, min(low, count - 1))
        }
        var out = Set<Int>()
        for row in range(p.y, q.y, grid.rows) {
            for col in range(p.x, q.x, grid.cols) { out.insert(row * grid.cols + col) }
        }
        return out
    }
}
