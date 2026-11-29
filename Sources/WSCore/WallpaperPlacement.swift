import AppKit

/// Where the enlarged wallpaper sits on screen. The wallpaper process draws it on the
/// desktop and the window slide draws it again inside its own window; both must use
/// exactly this, or a seam shows along the slide's edge.
public struct WallpaperPlacement {
    public let grid: Grid
    public let screenSize: CGSize
    public let scale: CGFloat

    /// Off, the image rests where the middle of the grid would put it.
    public var moves = true

    public init(grid: Grid, screenSize: CGSize, scale: CGFloat) {
        self.grid = grid; self.screenSize = screenSize; self.scale = scale
    }

    public var imageSize: CGSize { CGSize(width: screenSize.width * scale, height: screenSize.height * scale) }

    /// Bottom-left based position of the image for a camera anywhere on the grid.
    /// A slide curve that overshoots stops at the image's edge instead of showing past it.
    public func position(column: CGFloat, row: CGFloat) -> CGPoint {
        let fx = moves && grid.cols > 1 ? min(max(column / CGFloat(grid.cols - 1), 0), 1) : 0.5
        let fy = moves && grid.rows > 1 ? min(max(row / CGFloat(grid.rows - 1), 0), 1) : 0.5
        return CGPoint(x: -screenSize.width * (scale - 1) * fx, y: -screenSize.height * (scale - 1) * (1 - fy))
    }

    public func position(of index: Int) -> CGPoint {
        let i = max(0, min(index, grid.cols * grid.rows - 1))
        return position(column: CGFloat(i % grid.cols), row: CGFloat(i / grid.cols))
    }

    public func configure(_ layer: CALayer, image: NSImage, backingScale: CGFloat) {
        layer.contents = image
        layer.contentsGravity = .resizeAspectFill
        layer.contentsScale = backingScale
        layer.anchorPoint = .zero
        layer.bounds = CGRect(origin: .zero, size: imageSize)
    }
}
