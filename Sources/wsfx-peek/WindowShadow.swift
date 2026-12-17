import AppKit
import QuartzCore
import WSCore

/// The shadow WindowServer draws around a standard window, focused or not, for any size.
///
/// Window captures come without it. The templates in Resources are the real shadow of a
/// test window with the body cut out, reduced to its corners:
/// the edges in between do not change along their length, so stretching the middle
/// row and column gives the shadow of a window of any size.
struct WindowShadow {
    let image: CGImage
    /// Pixels per point of `image`.
    let scale: CGFloat
    /// How far the shadow reaches beyond the body, in points.
    let left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat

    static let focused = load("active")
    static let unfocused = load("inactive")

    static func of(focused: Bool) -> WindowShadow? { focused ? Self.focused : unfocused }

    private static func load(_ name: String) -> WindowShadow? {
        guard let url = Bundle.main.url(forResource: "shadow-\(name)", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let png = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let infoURL = Bundle.main.url(forResource: "shadow", withExtension: "json"),
              let data = try? Data(contentsOf: infoURL),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scale = info["scale"] as? Double, let m = info[name] as? [String: Double] else {
            debugLog("window shadow \(name) not found in the app bundle")
            return nil
        }
        let s = CGFloat(scale)
        // Decoded and in the display's colour space now, not by Core Animation at every commit.
        let image = displayReady(png)
        return WindowShadow(image: image, scale: s, left: CGFloat(m["left"] ?? 0) / s, top: CGFloat(m["top"] ?? 0) / s,
                            right: CGFloat(m["right"] ?? 0) / s, bottom: CGFloat(m["bottom"] ?? 0) / s)
    }

    /// The area the shadow of a body at `body` covers, in bottom-left based coordinates.
    func frame(around body: CGRect) -> CGRect {
        CGRect(x: body.minX - left, y: body.minY - bottom,
               width: body.width + left + right, height: body.height + top + bottom)
    }

    /// The middle row and column, the ones that stretch. Symmetric, so it does not matter
    /// which way up the layer counts.
    private var middle: CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return CGRect(x: (w / 2 - 1) / w, y: (h / 2 - 1) / h, width: 2 / w, height: 2 / h)
    }

    /// Shows the shadow in `layer`, around a body at `body` in its superlayer.
    func apply(to layer: CALayer, around body: CGRect) {
        layer.contents = image
        layer.contentsScale = scale
        layer.contentsCenter = middle
        layer.frame = frame(around: body)
    }

    /// Draws the shadow into `context` around a body at `body` (in the context's pixels,
    /// `pixelsPerPoint` of them per point).
    func draw(in context: CGContext, around body: CGRect, pixelsPerPoint: CGFloat) {
        let k = pixelsPerPoint / scale
        let out = frame(around: CGRect(x: body.minX / pixelsPerPoint, y: body.minY / pixelsPerPoint,
                                       width: body.width / pixelsPerPoint, height: body.height / pixelsPerPoint))
        let outer = CGRect(x: out.minX * pixelsPerPoint, y: out.minY * pixelsPerPoint,
                           width: out.width * pixelsPerPoint, height: out.height * pixelsPerPoint)
        let w = image.width, h = image.height
        // Source columns and rows (top-left based) and where they go (bottom-left based).
        let xs = [0, w / 2, w / 2, w]
        let ys = [0, h / 2, h / 2, h]
        let dx = [outer.minX, outer.minX + CGFloat(w / 2) * k, outer.maxX - CGFloat(w - w / 2) * k, outer.maxX]
        let dy = [outer.maxY, outer.maxY - CGFloat(h / 2) * k, outer.minY + CGFloat(h - h / 2) * k, outer.minY]
        for i in 0..<3 {
            for j in 0..<3 {
                // The middle piece is one pixel wide or high, stretched.
                let sx = i == 1 ? xs[1] - 1 : xs[i], sw = i == 1 ? 1 : xs[i + 1] - xs[i]
                let sy = j == 1 ? ys[1] - 1 : ys[j], sh = j == 1 ? 1 : ys[j + 1] - ys[j]
                let target = CGRect(x: dx[i], y: dy[j + 1], width: dx[i + 1] - dx[i], height: dy[j] - dy[j + 1])
                guard sw > 0, sh > 0, target.width > 0, target.height > 0,
                      let piece = image.cropping(to: CGRect(x: sx, y: sy, width: sw, height: sh)) else { continue }
                context.draw(piece, in: target)
            }
        }
    }
}
