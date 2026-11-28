import CoreGraphics

/// Workspace grid → where the enlarged wallpaper sits inside the screen.
public struct Grid {
    public var cols: Int
    public var rows: Int

    public init(cols: Int, rows: Int) { self.cols = cols; self.rows = rows }

    /// Position of workspace `index` as fractions in 0...1 (0 = left/top).
    public func fraction(of index: Int) -> (x: CGFloat, y: CGFloat) {
        let i = max(0, min(index, cols * rows - 1))
        let col = i % cols
        let row = i / cols
        return (
            cols > 1 ? CGFloat(col) / CGFloat(cols - 1) : 0.5,
            rows > 1 ? CGFloat(row) / CGFloat(rows - 1) : 0.5
        )
    }

    /// Origin of the enlarged image relative to the screen's top-left corner.
    /// Right of / below the current cell → image moves left / up, like the Hyprland version.
    public func imageOrigin(of index: Int, screen: CGSize, scale: CGFloat) -> CGPoint {
        let f = fraction(of: index)
        let overflowX = screen.width * (scale - 1)
        let overflowY = screen.height * (scale - 1)
        return CGPoint(x: -overflowX * f.x, y: -overflowY * f.y)
    }
}
