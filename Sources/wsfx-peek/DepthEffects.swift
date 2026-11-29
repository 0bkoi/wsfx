import AppKit
import QuartzCore
import WSCore

/// The new page comes in over the old one from the side the switch heads for, while the
/// old one draws back and fades: it has to be gone by the end, whatever covers it.
final class CoverEffect: StackedEffect {
    override func show(_ change: PageChange) {
        change.to.zPosition = 1
        let dx = change.direction.x * change.pageSize.width, dy = -change.direction.y * change.pageSize.height
        change.animate(change.to, "transform") {
            NSValue(caTransform3D: CATransform3DMakeTranslation(dx * (1 - $0), dy * (1 - $0), 0))
        }
        change.animate(change.from, "transform") {
            let s = 1 - 0.12 * $0
            return NSValue(caTransform3D: CATransform3DMakeScale(s, s, 1))
        }
        change.animate(change.from, "opacity") { max(0, 1 - $0) }
    }
}

/// The two pages are neighbouring faces of a cube that turns a quarter.
final class CubeEffect: StackedEffect {
    override func show(_ change: PageChange) {
        let sideways = change.sideways
        let size = change.pageSize
        // The cube's middle lies half a face behind the screen.
        let depth = (sideways ? size.width : size.height) / 2
        let sign = sideways ? change.direction.x : change.direction.y
        func face(_ angle: CGFloat) -> NSValue {
            var t = CATransform3DIdentity
            t.m34 = -1 / (2.2 * max(size.width, size.height))
            t = CATransform3DTranslate(t, 0, 0, -depth)
            t = CATransform3DRotate(t, angle, sideways ? 0 : 1, sideways ? 1 : 0, 0)
            return NSValue(caTransform3D: CATransform3DTranslate(t, 0, 0, depth))
        }
        for page in [change.from, change.to] { page.isDoubleSided = false }
        let quarter = sign * CGFloat.pi / 2
        change.animate(change.to, "transform") { face(quarter * CGFloat(1 - $0)) }
        change.animate(change.from, "transform") { face(-quarter * CGFloat($0)) }
    }
}
