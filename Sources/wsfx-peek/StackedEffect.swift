import AppKit
import QuartzCore
import WSCore

func makeEffect(_ style: SwitchStyle, grid: Grid) -> SwitchEffect {
    switch style {
    case .slide: SlideEffect(grid: grid)
    case .dissolve: DissolveEffect(grid: grid, style: style)
    case .blinds: BlindsEffect(grid: grid, style: style)
    case .cover: CoverEffect(grid: grid, style: style)
    case .circle: CircleEffect(grid: grid, style: style)
    case .cube: CubeEffect(grid: grid, style: style)
    }
}

/// One change of workspace, as an in-place effect sees it.
struct PageChange {
    let from: CALayer
    let to: CALayer
    /// Which way the grid is moved through: x +1 to the right, y +1 downwards.
    let direction: (x: CGFloat, y: CGFloat)
    let pageSize: CGSize
    let duration: Double
    /// The style's timing curve at even times, 0 to 1; it may overshoot.
    let progress: [Double]
    let settings: PeekSettings

    var sideways: Bool { direction.x != 0 }

    /// Animates `key` of `layer` through `value` of the progress, and leaves it at the end.
    func animate(_ layer: CALayer, _ key: String, _ value: (Double) -> Any) {
        let values = progress.map(value)
        layer.setValue(values[values.count - 1], forKeyPath: key)
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.duration = duration
        layer.add(animation, forKey: key)
    }
}

/// Effects that change workspaces in place: the pages lie on top of each other and only
/// how each is shown changes. The wallpaper still travels the grid underneath. A turn
/// mid-way starts over from the page that was coming in, unless the effect carries on.
class StackedEffect: SwitchEffect {
    let root = CALayer()
    private let style: SwitchStyle
    private let grid: Grid
    private var pageSize = CGSize.zero
    private(set) var pages: [Int: CALayer] = [:]
    /// The move planned, and the wallpaper's way in grid columns and rows.
    private var next: (from: Int, to: Int, continuing: Bool, travel: Motion, settings: PeekSettings)?
    private var travel: Motion?
    private var travelStart: CFTimeInterval = 0

    init(grid: Grid, style: SwitchStyle) {
        self.grid = grid
        self.style = style
        root.actions = ["sublayers": NSNull()]
    }

    /// The effect itself. Every page of `pages` is plain and hidden unless it says otherwise.
    func show(_ change: PageChange) {}

    /// False: the pages are left as they are on a turn, for the effect to go on from.
    var startsOver: Bool { true }

    func setUp(pageSize: CGSize, settings: PeekSettings) { self.pageSize = pageSize }

    func page(_ index: Int) -> CALayer {
        if let page = pages[index] { return page }
        let page = CALayer()
        page.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull(), "opacity": NSNull(),
                        "mask": NSNull(), "transform": NSNull(), "zPosition": NSNull()]
        // Anchored in the middle, so that transforms turn and scale about it.
        page.bounds = CGRect(origin: .zero, size: pageSize)
        page.position = CGPoint(x: pageSize.width / 2, y: pageSize.height / 2)
        page.opacity = 0        // until `run` says what shows
        root.addSublayer(page)
        pages[index] = page
        return page
    }

    private func cell(_ index: Int) -> CGPoint { CGPoint(x: index % grid.cols, y: index / grid.cols) }

    func plan(from: Int, to: Int, continuing: Bool, settings: PeekSettings) -> SwitchPlan {
        let now = continuing ? travel?.position(at: CACurrentMediaTime() - travelStart) : nil
        let way = Motion(from: now ?? cell(from), to: cell(to), duration: settings[style.duration] / 1000,
                         curve: settings.curve(style.curveKey, fallback: style.curveFallback))
        next = (from, to, continuing, way, settings)
        return SwitchPlan(duration: way.duration, visible: [from, to], wallpaperPath: way.samples())
    }

    func run() {
        guard let next else { return }
        let (from, to) = (page(next.from), page(next.to))
        if startsOver || !next.continuing {
            for page in pages.values {
                page.removeAllAnimations()
                page.mask = nil
                page.transform = CATransform3DIdentity
                page.zPosition = 0
                page.opacity = 0
            }
            from.opacity = 1
        }
        to.opacity = max(to.opacity, startsOver ? 1 : 0)
        let a = cell(next.from), b = cell(next.to)
        let sideways = abs(b.x - a.x) >= abs(b.y - a.y)
        let curve = next.settings.curve(style.curveKey, fallback: style.curveFallback)
        if next.from != next.to {
            show(PageChange(from: from, to: to,
                            direction: sideways ? (b.x > a.x ? 1 : -1, 0) : (0, b.y > a.y ? 1 : -1),
                            pageSize: pageSize, duration: next.travel.duration,
                            progress: (0...48).map { Motion.progress(Double($0) / 48, curve) },
                            settings: next.settings))
        }
        travel = next.travel
        travelStart = CACurrentMediaTime()
    }

    func reset() {
        for page in pages.values { page.removeFromSuperlayer() }
        pages = [:]
        next = nil
        travel = nil
    }
}

private func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

/// The old page fades out as the new one fades in. A turn mid-way carries on from
/// however much of each page shows.
final class DissolveEffect: StackedEffect {
    override var startsOver: Bool { false }

    override func show(_ change: PageChange) {
        for page in pages.values {
            let shown = Double(page.presentation()?.opacity ?? page.opacity)
            let goal: Double = page === change.to ? 1 : 0
            change.animate(page, "opacity") { shown + (goal - shown) * clamp($0) }
        }
    }
}
