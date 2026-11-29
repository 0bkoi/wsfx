import AppKit
import QuartzCore
import WSCore

/// Effects that change workspaces in place: the pages lie on top of each other and only
/// what shows of each changes. The wallpaper still travels the grid underneath.
final class StackedEffect: SwitchEffect {
    let root = CALayer()
    let style: SwitchStyle
    private let grid: Grid
    private var pageSize = CGSize.zero
    private var pages: [Int: CALayer] = [:]
    /// The move planned: where from and to, and the wallpaper's way in grid columns and rows.
    private var next: (from: Int, to: Int, continuing: Bool, travel: Motion)?
    private var travel: Motion?
    private var travelStart: CFTimeInterval = 0

    /// Gentle at both ends; the slide's own curve is for movement and may overshoot.
    private static let ease = [0.4, 0, 0.2, 1]
    private static let slats = 12

    init(grid: Grid, style: SwitchStyle) {
        self.grid = grid
        self.style = style
        root.actions = ["sublayers": NSNull()]
    }

    func setUp(pageSize: CGSize, settings: PeekSettings) { self.pageSize = pageSize }

    func page(_ index: Int) -> CALayer {
        if let page = pages[index] { return page }
        let page = CALayer()
        page.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull(),
                        "opacity": NSNull(), "mask": NSNull()]
        page.anchorPoint = .zero
        page.bounds = CGRect(origin: .zero, size: pageSize)
        page.opacity = 0        // until `run` says what shows
        root.addSublayer(page)
        pages[index] = page
        return page
    }

    private func cell(_ index: Int) -> CGPoint { CGPoint(x: index % grid.cols, y: index / grid.cols) }

    func plan(from: Int, to: Int, continuing: Bool, settings: PeekSettings) -> SwitchPlan {
        let now = continuing ? travel?.position(at: CACurrentMediaTime() - travelStart) : nil
        let way = Motion(from: now ?? cell(from), to: cell(to), duration: settings[.slideMs] / 1000, curve: Self.ease)
        next = (from, to, continuing, way)
        return SwitchPlan(duration: way.duration, visible: [from, to], wallpaperPath: way.samples())
    }

    func run() {
        guard let next else { return }
        switch style {
        case .blinds: blinds(from: next.from, to: next.to, duration: next.travel.duration)
        default: dissolve(from: next.from, to: next.to, continuing: next.continuing, duration: next.travel.duration)
        }
        travel = next.travel
        travelStart = CACurrentMediaTime()
    }

    private var timing: CAMediaTimingFunction {
        let p = Self.ease.map { Float($0) }
        return CAMediaTimingFunction(controlPoints: p[0], p[1], p[2], p[3])
    }

    private func animate(_ layer: CALayer, _ key: String, from: CGFloat, to: CGFloat, duration: Double) {
        layer.setValue(to, forKeyPath: key)
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = timing
        layer.add(animation, forKey: key)
    }

    /// A turn mid-way carries on from however much of each page shows.
    private func dissolve(from: Int, to: Int, continuing: Bool, duration: Double) {
        _ = page(from); _ = page(to)
        for (index, page) in pages {
            let shown = continuing ? CGFloat(page.presentation()?.opacity ?? page.opacity) : (index == from ? 1 : 0)
            animate(page, "opacity", from: shown, to: index == to ? 1 : 0, duration: duration)
        }
    }

    /// Each slat of the new page opens downwards over what is left of the old one. The
    /// two masks fill each other, since the pages are see-through between their windows.
    /// A turn mid-way starts over from the page that was coming in.
    private func blinds(from: Int, to: Int, duration: Double) {
        for (index, page) in pages {
            page.opacity = index == from || index == to ? 1 : 0
            page.mask = nil
        }
        page(from).opacity = 1
        page(to).opacity = 1
        guard from != to else { return }
        let height = pageSize.height / CGFloat(Self.slats)
        for (page, opening) in [(page(to), true), (page(from), false)] {
            let mask = CALayer()
            mask.frame = CGRect(origin: .zero, size: pageSize)
            for i in 0..<Self.slats {
                let slat = CALayer()
                slat.backgroundColor = NSColor.black.cgColor
                // The opening part hangs from the slat's top, the rest stands on its bottom.
                slat.anchorPoint = CGPoint(x: 0, y: opening ? 1 : 0)
                slat.position = CGPoint(x: 0, y: CGFloat(i + (opening ? 1 : 0)) * height)
                slat.bounds = CGRect(x: 0, y: 0, width: pageSize.width, height: 0)
                mask.addSublayer(slat)
                animate(slat, "bounds.size.height", from: opening ? 0 : height, to: opening ? height : 0, duration: duration)
            }
            page.mask = mask
        }
    }

    func reset() {
        for page in pages.values { page.removeFromSuperlayer() }
        pages = [:]
        next = nil
        travel = nil
    }
}
