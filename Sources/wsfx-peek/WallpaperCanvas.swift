import AppKit
import QuartzCore
import WSCore

/// The wallpaper's picture, the particles over it, and their place. It is drawn once; the desktop window and the
/// window slide's panel each hold a view of it, so the two cannot part.
final class WallpaperCanvas {
    private let root = CALayer()
    private let picture = CALayer()
    private let shared: SharedLayer
    private let backingScale: CGFloat
    private var video: WallpaperVideo?
    private var particles: WallpaperParticles?
    /// Whether what can move does; it holds still otherwise.
    var plays = true {
        didSet {
            video?.plays = plays
            particles?.plays = plays
        }
    }
    var hasMotion: Bool { video != nil || particles != nil }

    init?(size: CGSize, backingScale: CGFloat) {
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

    /// Puts particles over the picture, or takes them away. Cheap when nothing changed.
    func show(_ style: ParticleStyle, amount: Double, rate: Double, placement: WallpaperPlacement) {
        withoutActions {
            if style != particles?.style ?? .off || (style != .off && amount != particles?.amount) {
                particles?.layer.removeFromSuperlayer()
                particles = WallpaperParticles(style, amount: amount, rate: rate)
                particles?.plays = plays
                if let particles {
                    root.addSublayer(particles.layer)
                    particles.layer.position = picture.position * Self.particleDepth
                }
            }
            particles?.rate = rate
            let screen = placement.screenSize, picture = placement.imageSize
            particles?.resize(to: CGSize(width: screen.width + (picture.width - screen.width) * Self.particleDepth,
                                         height: screen.height + (picture.height - screen.height) * Self.particleDepth))
        }
    }

    // MARK: Moving

    /// What parallax moves, and how far for each point the picture moves.
    private var planes: [(layer: CALayer, depth: CGFloat)] {
        [(picture, 1)] + (particles.map { [($0.layer, Self.particleDepth)] } ?? [])
    }

    /// Nearer than the picture, so particles travel further.
    private static let particleDepth: CGFloat = 1.6

    /// Without animating. Leaves a picture that is already on its way there alone.
    func place(at target: CGPoint) {
        if !isHeading(to: target) { track(target) }
    }

    /// Follows a drag.
    func track(_ position: CGPoint) {
        for plane in planes { plane.layer.removeAnimation(forKey: "parallax") }
        set(position)
    }

    func spring(to target: CGPoint) {
        // Already heading there (the goto notice beat Rift's event): re-adding would reset the velocity.
        if isHeading(to: target) { return }
        // Continue from wherever the previous animation currently is.
        let starts = planes.map { shown($0.layer) }
        set(target)

        // Damping ratio ~0.9: a hint of overshoot over the long wallpaper travel, then settles.
        let now = CACurrentMediaTime()
        for (plane, from) in zip(planes, starts) {
            let a = CASpringAnimation(keyPath: "position")
            a.fromValue = NSValue(point: from)
            a.toValue = NSValue(point: target * plane.depth)
            a.mass = 1
            a.stiffness = 140
            a.damping = 21
            a.duration = a.settlingDuration
            a.beginTime = now
            plane.layer.add(a, forKey: "parallax")
        }
    }

    /// Takes the window slide's path. `joining`: the picture was not on it yet, so what
    /// it is off by is blended away over the move.
    func travel(_ path: [CGPoint], duration: Double, joining: Bool) {
        guard let first = path.first, let target = path.last else { return }
        let starts = planes.map { shown($0.layer) }
        set(target)
        for (plane, start) in zip(planes, starts) {
            var points = path.map { $0 * plane.depth }
            if joining, points.count > 1 {
                let off = CGPoint(x: start.x - first.x * plane.depth, y: start.y - first.y * plane.depth)
                for i in points.indices {
                    let left = 1 - CGFloat(i) / CGFloat(points.count - 1)
                    points[i].x += off.x * left
                    points[i].y += off.y * left
                }
            }
            let a = CAKeyframeAnimation(keyPath: "position")
            a.values = points.map { NSValue(point: $0) }
            a.duration = duration
            plane.layer.add(a, forKey: "parallax")
        }
    }

    private func shown(_ layer: CALayer) -> CGPoint { layer.presentation()?.position ?? layer.position }

    /// The slide's path ends in fractional cells, which can miss a whole one by a rounding error.
    private func isHeading(to target: CGPoint) -> Bool {
        abs(picture.position.x - target.x) < 0.5 && abs(picture.position.y - target.y) < 0.5
    }

    private func set(_ position: CGPoint) {
        withoutActions { for plane in planes { plane.layer.position = position * plane.depth } }
    }

    private func withoutActions(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

private func * (point: CGPoint, factor: CGFloat) -> CGPoint { CGPoint(x: point.x * factor, y: point.y * factor) }
