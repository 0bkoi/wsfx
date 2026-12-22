import AppKit
import QuartzCore
import WSCore

/// The wallpaper's picture and its place. It is drawn once; the desktop window and the
/// window slide's panel each hold a view of it, so the two cannot part.
final class WallpaperCanvas {
    private let picture = CALayer()
    private let shared: SharedLayer
    private let backingScale: CGFloat
    private var video: WallpaperVideo?
    /// Whether a video runs; it holds its frame otherwise.
    var plays = true { didSet { video?.plays = plays } }

    init?(size: CGSize, backingScale: CGFloat) {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.addSublayer(picture)
        guard let shared = SharedLayer(root) else { return nil }
        self.shared = shared
        self.backingScale = backingScale
    }

    func makeView() -> CALayer { shared.makeView() }

    /// Another picture or zoom. The video at `path`, if any, is drawn over `image`, which
    /// shows until the video's first frame is there.
    func show(_ image: NSImage, video path: String? = nil, placement: WallpaperPlacement) {
        withoutActions {
            placement.configure(picture, image: image, backingScale: backingScale)
            if path != video?.path {
                video?.plays = false
                video?.layer.removeFromSuperlayer()
                video = path.map(WallpaperVideo.init)
                video?.plays = plays
                if let video { picture.addSublayer(video.layer) }
            }
            video?.layer.frame = picture.bounds
        }
    }

    /// Without animating. Leaves a picture that is already on its way there alone.
    func place(at target: CGPoint) {
        if !isHeading(to: target) { track(target) }
    }

    /// Follows a drag.
    func track(_ position: CGPoint) {
        picture.removeAnimation(forKey: "parallax")
        set(position)
    }

    func spring(to target: CGPoint) {
        // Already heading there (the goto notice beat Rift's event): re-adding would reset the velocity.
        if isHeading(to: target) { return }
        // Continue from wherever the previous animation currently is.
        let from = shown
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
        picture.add(a, forKey: "parallax")
    }

    /// Takes the window slide's path. `joining`: the picture was not on it yet, so what
    /// it is off by is blended away over the move.
    func travel(_ path: [CGPoint], duration: Double, joining: Bool) {
        var points = path
        guard let first = points.first, let target = points.last else { return }
        if joining, points.count > 1 {
            let off = CGPoint(x: shown.x - first.x, y: shown.y - first.y)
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
        picture.add(a, forKey: "parallax")
    }

    private var shown: CGPoint { picture.presentation()?.position ?? picture.position }

    /// The slide's path ends in fractional cells, which can miss a whole one by a rounding error.
    private func isHeading(to target: CGPoint) -> Bool {
        abs(picture.position.x - target.x) < 0.5 && abs(picture.position.y - target.y) < 0.5
    }

    private func set(_ position: CGPoint) { withoutActions { picture.position = position } }

    private func withoutActions(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
