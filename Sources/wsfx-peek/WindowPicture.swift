import AppKit
import QuartzCore

/// A window whose size changes while it is drawn. Its capture is never scaled: it stays
/// at its own size in the top left, what does not fit is cut off, and what it does not
/// reach is filled with the window's own background. Nothing is painted under the capture
/// itself, so a translucent window keeps its color. A capture at the new size fades in
/// when it arrives.
final class WindowPicture {
    let layer = CALayer()
    private let clip = CALayer()
    /// WindowServer's shadow, which the capture has not got.
    private let shade = WindowPicture.sheet()
    /// Has the focused window's shadow, which is larger.
    var focused = false {
        didSet { if focused != oldValue { arrange(layer.bounds.size) } }
    }
    private var image = WindowPicture.sheet()
    /// The size the solid captures reach; `captured` runs ahead of it while one fades in.
    private var covered = CGSize.zero
    private var alpha: CGFloat = 0
    /// The parts of the frame right of and below the solid capture.
    private let right = WindowPicture.sheet()
    private let below = WindowPicture.sheet()
    /// The size, in points, of the window body the current contents show.
    private var captured = CGSize.zero
    /// A fresh capture at the new size is showing; cached ones must not replace it.
    private(set) var redrawn = false

    private static let still: [String: CAAction] =
        ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "backgroundColor": NSNull()]

    private static func sheet() -> CALayer {
        let sheet = CALayer()
        sheet.actions = still
        return sheet
    }

    init() {
        for l in [layer, clip] { l.actions = Self.still }
        clip.masksToBounds = true
        clip.cornerRadius = 10
        for l in [right, below, image] { clip.addSublayer(l) }
        layer.addSublayer(shade)
        layer.addSublayer(clip)
    }

    /// Shows `contents`, a capture of the body when it was `size`.
    func show(_ contents: CGImage, size: CGSize) {
        guard !redrawn else { return }
        image.contents = contents
        image.frame = Self.pinned(size)
        captured = size
        covered = size
        if let color = Self.background(of: contents) { paint(color) }
        arrange(layer.bounds.size)
    }

    /// Moves to `frame`, the window body, at once.
    func place(_ frame: CGRect) {
        layer.frame = frame
        arrange(frame.size)
    }

    func glide(to frame: CGRect, duration: Double, timing: CAMediaTimingFunction) {
        let parts = [layer, clip, image, right, below, shade]
        let old = parts.map { l -> (CGPoint, CGRect) in
            let shown = l.presentation() ?? l
            return (shown.position, shown.bounds)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(frame)
        for (l, from) in zip(parts, old) {
            for (key, value) in [("position", NSValue(point: from.0)), ("bounds", NSValue(rect: from.1))] {
                let animation = CABasicAnimation(keyPath: key)
                animation.fromValue = value
                animation.duration = duration
                animation.timingFunction = timing
                l.add(animation, forKey: key)
            }
        }
        CATransaction.commit()
    }

    func fade(to contents: CGImage, size: CGSize, duration: Double) {
        let old = image
        let new = Self.sheet()
        new.contents = contents
        new.frame = Self.pinned(size)
        captured = size
        redrawn = true
        image = new
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.addSublayer(new)
        // The old capture and the fill stay as they are until the new one is solid:
        // taking either away sooner shows what is behind the window.
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = duration
        new.add(animation, forKey: "opacity")
        CATransaction.commit()
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [self] in
            guard image === new else { return old.removeFromSuperlayer() }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            old.removeFromSuperlayer()
            // An app that has not drawn all of its new size yet leaves it see-through:
            // keep the fill under such a capture.
            if let color = Self.background(of: contents), color.alpha >= alpha - 0.05 {
                covered = size
                paint(color)
                arrange(layer.bounds.size)
            }
            CATransaction.commit()
        }
    }

    /// A capture of `size` against the top left. The clip's coordinates count down from
    /// its top edge (`arrange`), so it stays there while the frame changes.
    private static func pinned(_ size: CGSize) -> CGRect {
        CGRect(x: 0, y: -size.height, width: size.width, height: size.height)
    }

    private func arrange(_ size: CGSize) {
        clip.bounds = CGRect(x: 0, y: -size.height, width: size.width, height: size.height)
        clip.position = CGPoint(x: size.width / 2, y: size.height / 2)
        right.frame = CGRect(x: covered.width, y: -size.height, width: max(0, size.width - covered.width), height: size.height)
        below.frame = CGRect(x: 0, y: -size.height, width: min(size.width, covered.width),
                             height: max(0, size.height - covered.height))
        if let shadow = WindowShadow.of(focused: focused) {
            shadow.apply(to: shade, around: CGRect(origin: .zero, size: size))
        }
    }

    private func paint(_ color: CGColor) {
        alpha = color.alpha
        right.backgroundColor = color
        below.backgroundColor = color
    }

    /// The color just above the bottom edge, in the middle: a window's plain background
    /// more often than not.
    private static func background(of contents: CGImage) -> CGColor? {
        let spot = CGRect(x: contents.width / 2, y: max(0, contents.height - 6), width: 1, height: 1)
        guard let pixel = contents.cropping(to: spot), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = data.bindMemory(to: UInt8.self, capacity: 4)
        let alpha = CGFloat(c[3]) / 255
        let part = { (i: Int) in alpha > 0 ? min(1, CGFloat(c[i]) / 255 / alpha) : 0 }
        return CGColor(srgbRed: part(0), green: part(1), blue: part(2), alpha: alpha)
    }
}
