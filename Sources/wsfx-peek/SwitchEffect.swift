import AppKit
import QuartzCore
import WSCore

/// What one move looks like, worked out before anything is animated.
struct SwitchPlan {
    let duration: Double
    /// Workspaces that can come into view, so their pages need filling.
    let visible: Set<Int>
    /// Column and row, fractional, at even times; the wallpaper's parallax follows it.
    let wallpaperPath: [CGPoint]
}

/// How a switch looks. Each workspace is a page the size of the stage, holding pictures
/// of its windows where they are on screen; `WindowSlide` fills the pages and deals with
/// captures and Rift. An effect only places and animates the pages. To use one: `setUp`,
/// then for every key press `plan`, fill the planned pages, and `run`.
protocol SwitchEffect: AnyObject {
    /// Holds the pages; the same layer for the effect's whole life.
    var root: CALayer { get }
    /// Pages are `pageSize`. Called when the stage is built, not on a turn mid-move.
    func setUp(pageSize: CGSize, settings: PeekSettings)
    func page(_ index: Int) -> CALayer   // its bounds are the page, for clipping to
    /// A move from `from` to `to`; while one is under way, a turn from wherever it is now.
    func plan(from: Int, to: Int, continuing: Bool, settings: PeekSettings) -> SwitchPlan
    /// Starts the move last planned. Called inside the transaction that moves the wallpaper.
    func run()
    /// Drops the pages and their animations.
    func reset()
}

/// A layer that only positions what is in it, and never animates by itself.
private func holder() -> CALayer {
    let layer = CALayer()
    layer.anchorPoint = .zero
    layer.bounds = .zero
    layer.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull()]
    return layer
}

/// The pages lie like the grid, and a camera moves across them. A key press mid-slide
/// turns the camera toward the new page, so any sequence of directions follows the grid.
final class SlideEffect: SwitchEffect {
    let root = holder()
    private let grid: Grid
    private var geometry: SlideGeometry
    private var pageSize = CGSize.zero
    private var pages: [Int: CALayer] = [:]
    /// The move planned, the one running, and when that one started.
    private var next: (motion: Motion, path: [CGPoint])?
    private var motion: Motion?
    private var motionStart: CFTimeInterval = 0

    init(grid: Grid) {
        self.grid = grid
        geometry = SlideGeometry(grid: grid, pageSize: .zero, spacing: 0)
    }

    func setUp(pageSize: CGSize, settings: PeekSettings) {
        self.pageSize = pageSize
        geometry = SlideGeometry(grid: grid, pageSize: pageSize, spacing: settings[.slideGap])
    }

    func page(_ index: Int) -> CALayer {
        if let page = pages[index] { return page }
        let page = holder()
        page.bounds.size = pageSize
        page.position = geometry.page(index)
        root.addSublayer(page)
        pages[index] = page
        return page
    }

    func plan(from: Int, to: Int, continuing: Bool, settings: PeekSettings) -> SwitchPlan {
        // Position as drawn, so a turn never jumps; the speed comes from the move's own math,
        // whose clock runs a few ms off the render server's.
        let current = root.presentation()?.position ?? root.position
        let speed = motion?.velocity(at: CACurrentMediaTime() - motionStart) ?? .zero
        let start = continuing ? current : geometry.camera(from)
        let end = geometry.camera(to)
        let base = settings[.slideMs] / 1000
        let curve = settings.curve(SlideCurve.key, fallback: SlideCurve.fallback)
        let motion = continuing
            ? Motion.turn(from: start, to: end, duration: base, velocity: speed, curve: curve)
            : Motion(from: start, to: end, duration: base, curve: curve)
        let path = motion.samples()
        next = (motion, path)
        // A reversal travels a little past its start before turning back.
        let visible = path.reduce(into: Set<Int>()) { $0.formUnion(geometry.visible(between: $1, end)) }
        return SwitchPlan(duration: motion.duration, visible: visible,
                          wallpaperPath: path.map { geometry.gridPoint($0) })
    }

    func run() {
        guard let next else { return }
        root.position = next.path[next.path.count - 1]
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = next.path.map { NSValue(point: $0) }
        animation.duration = next.motion.duration
        root.add(animation, forKey: "camera")
        motion = next.motion
        motionStart = CACurrentMediaTime()
    }

    /// Column and row, fractional, as drawn right now.
    var shown: CGPoint { geometry.gridPoint(root.presentation()?.position ?? root.position) }

    /// Puts the camera where the fingers have it, without animating. Returns the workspaces in view.
    func place(at point: CGPoint) -> Set<Int> {
        let camera = geometry.camera(at: point)
        root.removeAnimation(forKey: "camera")
        motion = nil
        root.position = camera
        return geometry.visible(between: camera, camera)
    }

    func reset() {
        root.removeAllAnimations()
        for page in pages.values { page.removeFromSuperlayer() }
        pages = [:]
        next = nil
        motion = nil
    }
}
