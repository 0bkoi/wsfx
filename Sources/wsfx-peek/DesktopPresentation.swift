import AppKit
import QuartzCore
import WSCore

/// A borderless window above the system wallpaper and below desktop icons.
final class DesktopPresentation {
    private let window: NSWindow
    private let imageLayer = CALayer()
    private let screen: NSScreen

    init(screen: NSScreen, image: NSImage, placement: WallpaperPlacement, at position: CGPoint) {
        self.screen = screen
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

        show(image, placement: placement)
        place(at: position)
        window.orderFrontRegardless()
    }

    func close() { window.orderOut(nil) }

    /// Another image or zoom.
    func show(_ image: NSImage, placement: WallpaperPlacement) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placement.configure(imageLayer, image: image, backingScale: screen.backingScaleFactor)
        CATransaction.commit()
    }

    /// The slide's path ends in fractional cells, which can miss a whole one by a rounding error.
    private func isHeading(to target: CGPoint) -> Bool {
        abs(imageLayer.position.x - target.x) < 0.5 && abs(imageLayer.position.y - target.y) < 0.5
    }

    private func set(_ position: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.position = position
        CATransaction.commit()
    }

    /// Without animating. Leaves an image that is already on its way there alone.
    func place(at target: CGPoint) {
        if isHeading(to: target) { return }
        imageLayer.removeAnimation(forKey: "parallax")
        set(target)
    }

    /// Follows a drag.
    func track(_ position: CGPoint) {
        imageLayer.removeAnimation(forKey: "parallax")
        set(position)
    }

    func spring(to target: CGPoint) {
        // Already heading there (the goto notice beat Rift's event): re-adding would reset the velocity.
        if isHeading(to: target) { return }
        // Continue from wherever the previous animation currently is.
        let from = imageLayer.presentation()?.position ?? imageLayer.position
        set(target)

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

    /// Takes the window slide's path. `joining`: the desktop was not on it yet, so what
    /// it is off by is blended away over the move.
    func travel(_ path: [CGPoint], duration: Double, joining: Bool) {
        var points = path
        guard let first = points.first, let target = points.last else { return }
        if joining {
            let now = imageLayer.presentation()?.position ?? imageLayer.position
            let off = CGPoint(x: now.x - first.x, y: now.y - first.y)
            for i in points.indices {
                let left = 1 - CGFloat(i) / CGFloat(points.count - 1)
                points[i].x += off.x * left
                points[i].y += off.y * left
            }
        }
        set(target)
        let a = CAKeyframeAnimation(keyPath: "position")
        a.values = points.map { NSValue(point: $0) }
        a.duration = duration
        imageLayer.add(a, forKey: "parallax")
    }
}
