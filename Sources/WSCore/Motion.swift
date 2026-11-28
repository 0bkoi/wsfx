import CoreGraphics

/// A camera move that can be asked where it is and how fast it is going, so a key
/// press mid-slide continues from the same velocity on both axes.
public struct Motion {
    private enum Shape {
        /// Starts at rest and follows the cubic bezier timing curve `[x1, y1, x2, y2]`.
        case curve([Double])
        /// Starts at this velocity (units per second) and comes to rest at the end.
        case velocity(CGPoint)
    }

    public let from: CGPoint
    public let to: CGPoint
    public let duration: Double
    private let shape: Shape

    public init(from: CGPoint, to: CGPoint, duration: Double, curve: [Double]) {
        self.from = from; self.to = to; self.duration = duration
        shape = .curve(curve)
    }

    /// A cubic Hermite segment. A speed too high to stop within the remaining distance
    /// is limited, so an axis heading the right way never overshoots.
    public init(from: CGPoint, to: CGPoint, duration: Double, velocity: CGPoint) {
        self.from = from; self.to = to; self.duration = duration
        func limited(_ v: CGFloat, _ delta: CGFloat) -> CGFloat {
            guard v * delta > 0 else { return v }
            let most: CGFloat = 3 * abs(delta) / CGFloat(duration)
            return min(max(v, -most), most)
        }
        shape = .velocity(CGPoint(x: limited(velocity.x, to.x - from.x), y: limited(velocity.y, to.y - from.y)))
    }

    /// A key press mid-slide. A curve that starts fast simply starts over from where
    /// the camera is, so every press visibly answers. One that starts slowly would
    /// stall there, so the current velocity is carried into a slightly shorter move.
    public static func turn(from: CGPoint, to: CGPoint, duration: Double, velocity: CGPoint, curve: [Double]) -> Motion {
        curve[1] > curve[0]
            ? Motion(from: from, to: to, duration: duration, curve: curve)
            : Motion(from: from, to: to, duration: duration * 0.8, velocity: velocity)
    }

    public func position(at time: Double) -> CGPoint {
        let s = min(max(time / duration, 0), 1)
        switch shape {
        case .curve(let p):
            let k = Self.progress(s, p)
            return CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
        case .velocity(let v):
            let a = (2 * s - 3) * s * s + 1, b = ((s - 2) * s + 1) * s * duration, c = (3 - 2 * s) * s * s
            return CGPoint(x: a * from.x + b * v.x + c * to.x, y: a * from.y + b * v.y + c * to.y)
        }
    }

    public func velocity(at time: Double) -> CGPoint {
        guard time < duration else { return .zero }
        let h = 0.001, a = max(0, time - h), b = min(duration, time + h)
        let p = position(at: a), q = position(at: b)
        return CGPoint(x: (q.x - p.x) / (b - a), y: (q.y - p.y) / (b - a))
    }

    /// Evenly timed positions, both ends included, for a linear keyframe animation.
    public func samples(_ count: Int = 48) -> [CGPoint] {
        (0...count).map { position(at: duration * Double($0) / Double(count)) }
    }

    /// y of the bezier at horizontal position `x`; x(t) is monotonic, so bisect.
    public static func progress(_ x: Double, _ p: [Double]) -> Double {
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var low = 0.0, high = 1.0
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if bezier(mid, p[0], p[2]) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, p[1], p[3])
    }
}
