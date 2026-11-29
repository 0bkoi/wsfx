import AppKit
import QuartzCore
import WSCore

// Effects that uncover the new page through a shape. The pages are see-through between
// their windows, so the old page is masked by everything outside that shape.

private func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

/// Masks `change.to` with the path `shape` gives at each progress, and `change.from`
/// with the rest of the page.
private func uncover(_ change: PageChange, shape: (Double) -> CGPath, rest: (Double) -> CGPath) {
    func apply(_ page: CALayer, _ path: (Double) -> CGPath, _ rule: CAShapeLayerFillRule) {
        let mask = CAShapeLayer()
        mask.actions = ["path": NSNull()]
        mask.frame = CGRect(origin: .zero, size: change.pageSize)
        mask.fillRule = rule
        mask.fillColor = NSColor.black.cgColor
        page.mask = mask
        change.animate(mask, "path") { path(clamp($0)) }
    }
    apply(change.to, shape, .nonZero)
    apply(change.from, rest, .evenOdd)
}

/// Slats open one way, all together. Following the switch, they stand upright for a
/// sideways one and lie flat for an up or down one, opening the way it goes.
///
/// Each slat is a layer, not a part of a shape: a shape whose parts shrink to nothing
/// was seen to render as warped bands for a frame.
final class BlindsEffect: StackedEffect {
    override func show(_ change: PageChange) {
        let count = Int(change.settings[.blindsSlats])
        let upright = switch change.settings[.blindsDirection] {
        case "horizontal": false
        case "vertical": true
        default: change.sideways
        }
        // Layers count y upwards: going down the grid opens towards smaller y.
        let forward = upright ? change.direction.x >= 0 : change.direction.y < 0
        let size = change.pageSize
        let width = (upright ? size.width : size.height) / CGFloat(count)
        for (page, opening) in [(change.to, true), (change.from, false)] {
            let mask = CALayer()
            mask.frame = CGRect(origin: .zero, size: size)
            // The opening part grows from one side of the slat, the rest keeps to the other.
            let fromStart = opening == forward
            for i in 0..<count {
                let slat = CALayer()
                slat.actions = ["bounds": NSNull(), "position": NSNull()]
                slat.backgroundColor = NSColor.black.cgColor
                let edge = (CGFloat(i) + (fromStart ? 0 : 1)) * width
                slat.anchorPoint = upright ? CGPoint(x: fromStart ? 0 : 1, y: 0) : CGPoint(x: 0, y: fromStart ? 0 : 1)
                slat.position = upright ? CGPoint(x: edge, y: 0) : CGPoint(x: 0, y: edge)
                slat.bounds = CGRect(x: 0, y: 0, width: upright ? 0 : size.width, height: upright ? size.height : 0)
                mask.addSublayer(slat)
                change.animate(slat, upright ? "bounds.size.width" : "bounds.size.height") {
                    width * CGFloat(opening ? clamp($0) : 1 - clamp($0))
                }
            }
            page.mask = mask
        }
    }
}

/// The new page grows out of a circle, from the edge the switch heads for or the middle.
final class CircleEffect: StackedEffect {
    override func show(_ change: PageChange) {
        let size = change.pageSize
        var center = CGPoint(x: size.width / 2, y: size.height / 2)
        if change.settings[.circleOrigin] == "edge" {
            center.x += change.direction.x * size.width / 2
            center.y -= change.direction.y * size.height / 2
        }
        // Reaches the farthest corner.
        let radius = hypot(max(center.x, size.width - center.x), max(center.y, size.height - center.y))
        func circle(_ k: Double) -> CGPath {
            // Never nothing: see `BlindsEffect` on empty shapes.
            let r = max(radius * k, 1)
            return CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
        }
        uncover(change, shape: circle, rest: { k in
            let path = CGMutablePath()
            path.addRect(CGRect(origin: .zero, size: size))
            path.addPath(circle(k))
            return path
        })
    }
}
