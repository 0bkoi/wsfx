import AppKit
import QuartzCore
import WSCore

/// A borderless window above the system wallpaper and below desktop icons.
final class DesktopPresentation {
    private let window: NSWindow
    private let imageLayer = CALayer()
    private let grid: Grid
    private let screen: NSScreen
    private var placement: WallpaperPlacement

    init(screen: NSScreen, image: NSImage, grid: Grid, scale: CGFloat) {
        self.grid = grid
        self.screen = screen
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: scale)

        window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                          backing: .buffered, defer: false, screen: screen)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.addSublayer(imageLayer)
        window.contentView = view

        placement.configure(imageLayer, image: image, backingScale: screen.backingScaleFactor)
        move(to: 0, animated: false)
        window.orderFrontRegardless()
    }

    func close() { window.orderOut(nil) }

    /// Another image or zoom.
    func show(_ image: NSImage, scale: CGFloat) {
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placement.configure(imageLayer, image: image, backingScale: screen.backingScaleFactor)
        CATransaction.commit()
    }

    /// Puts the image where it belongs for `index` without animating, unless it is on its way.
    func rest(at index: Int) {
        placement.moves = PeekSettings.load()[.parallax]
        if imageLayer.position != placement.position(of: index) { move(to: index, animated: false) }
    }

    /// Replaces any spring in progress with the window slide's own path.
    func follow(_ path: [CGPoint], duration: Double) {
        placement.moves = PeekSettings.load()[.parallax]
        var points = path.map { placement.position(column: $0.x, row: $0.y) }
        guard let first = points.first, let target = points.last else { return }
        // The wallpaper may already be a little off the camera: blend that away over the move.
        let now = imageLayer.presentation()?.position ?? imageLayer.position
        let off = CGPoint(x: now.x - first.x, y: now.y - first.y)
        for i in points.indices {
            let left = 1 - CGFloat(i) / CGFloat(points.count - 1)
            points[i].x += off.x * left
            points[i].y += off.y * left
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.position = target
        CATransaction.commit()
        let a = CAKeyframeAnimation(keyPath: "position")
        a.values = points.map { NSValue(point: $0) }
        a.duration = duration
        imageLayer.add(a, forKey: "parallax")
    }

    func move(to index: Int, animated: Bool) {
        placement.moves = PeekSettings.load()[.parallax]
        let target = placement.position(of: index)

        // Already heading there (the goto notice beat Rift's event): re-adding would reset the velocity.
        if imageLayer.position == target { return }
        // Continue from wherever the previous animation currently is.
        let from = imageLayer.presentation()?.position ?? imageLayer.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.position = target
        CATransaction.commit()
        guard animated, from != target else { return }

        // Damping ratio ~0.9: a hint of overshoot over the long wallpaper travel, then settles.
        let a = CASpringAnimation(keyPath: "position")
        a.fromValue = NSValue(point: from)
        a.toValue = NSValue(point: target)
        a.mass = 1
        a.stiffness = 140
        a.damping = 21
        a.duration = a.settlingDuration
        a.beginTime = CACurrentMediaTime()
        imageLayer.add(a, forKey: "parallax")
    }
}
