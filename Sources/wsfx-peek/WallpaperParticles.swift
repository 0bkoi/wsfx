import AppKit
import QuartzCore
import WSCore

/// Particles drifting over the wallpaper. Each step has the whole desktop drawn again, and
/// every blurred window over it, so they do not run by themselves at the display's rate:
/// the emitter's clock stands still and is put forward so many times a second. The GPU's
/// time goes by that number; how many particles there are hardly matters.
final class WallpaperParticles {
    let style: ParticleStyle
    let amount: Double
    /// Steps a second.
    var rate: Double {
        didSet { if rate != oldValue, plays { plays = false; plays = true } }
    }
    /// Moves with the parallax, on the usual clock.
    let layer = CALayer()
    private let emitter = CAEmitterLayer()
    /// The emitter's time. It starts long after 0, so the particles are already spread out.
    private var time = 1000.0
    private var timer: Timer?

    init?(_ style: ParticleStyle, amount: Double, rate: Double) {
        guard style != .off else { return nil }
        self.style = style
        self.amount = amount
        self.rate = rate
        layer.anchorPoint = .zero
        layer.addSublayer(emitter)
        emitter.speed = 0
        emitter.timeOffset = time
    }

    deinit { timer?.invalidate() }

    /// Covers `size`, which is more than the screen by what parallax moves through.
    func resize(to size: CGSize) {
        guard layer.bounds.size != size else { return }
        layer.bounds = CGRect(origin: .zero, size: size)
        emitter.frame = layer.bounds
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        // Birth rates are for this area, so another screen looks as full.
        let births = Float(amount * size.width * size.height / 2_000_000)
        switch style {
        case .off: break
        case .bubbles:
            emitter.emitterShape = .rectangle
            emitter.emitterSize = CGSize(width: size.width, height: 1)
            emitter.emitterPosition = CGPoint(x: middle.x, y: -20)
            emitter.emitterCells = [
                rising(Self.bubble, height: size.height, speed: 34, scale: 0.16, alpha: 0.45, rate: 1.1 * births),
                rising(Self.bubble, height: size.height, speed: 62, scale: 0.42, alpha: 0.6, rate: 0.35 * births),
            ]
        case .snow:
            emitter.emitterShape = .rectangle
            emitter.emitterSize = CGSize(width: size.width * 1.2, height: 1)
            emitter.emitterPosition = CGPoint(x: middle.x, y: size.height + 20)
            emitter.emitterCells = [
                falling(height: size.height, speed: 38, scale: 0.15, alpha: 0.65, rate: 8 * births),
                falling(height: size.height, speed: 70, scale: 0.32, alpha: 0.9, rate: 3.5 * births),
            ]
        case .fireflies:
            emitter.emitterShape = .rectangle
            emitter.emitterSize = size
            emitter.emitterPosition = middle
            emitter.renderMode = .additive
            emitter.emitterCells = [firefly(rate: 7 * births)]
        }
    }

    var plays = false {
        didSet {
            guard plays != oldValue else { return }
            timer?.invalidate()
            timer = nil
            guard plays else { return }
            var last = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1 / rate, repeats: true) { [weak self] _ in
                guard let self else { return }
                let now = CACurrentMediaTime()
                self.time += now - last
                last = now
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.emitter.timeOffset = self.time
                CATransaction.commit()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    // MARK: Kinds

    private func cell(_ image: CGImage?, scale: CGFloat, alpha: Float, rate: Float) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.contentsScale = 2
        cell.scale = scale
        cell.scaleRange = scale * 0.6
        cell.color = CGColor(gray: 1, alpha: CGFloat(alpha))
        cell.alphaRange = alpha * 0.4
        cell.birthRate = rate
        return cell
    }

    private func rising(_ image: CGImage?, height: CGFloat, speed: CGFloat, scale: CGFloat, alpha: Float, rate: Float) -> CAEmitterCell {
        let cell = cell(image, scale: scale, alpha: alpha, rate: rate)
        cell.velocity = speed
        cell.velocityRange = speed * 0.3
        cell.emissionLongitude = .pi / 2
        cell.emissionRange = .pi / 14
        cell.lifetime = Float((height + 40) / (speed * 0.7))
        return cell
    }

    private func falling(height: CGFloat, speed: CGFloat, scale: CGFloat, alpha: Float, rate: Float) -> CAEmitterCell {
        let cell = rising(Self.glow, height: height, speed: speed, scale: scale, alpha: alpha, rate: rate)
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = .pi / 6
        return cell
    }

    /// Grows out of nothing as it fades, so none pops up or goes out at once.
    private func firefly(rate: Float) -> CAEmitterCell {
        let cell = cell(Self.glow, scale: 0, alpha: 1, rate: rate)
        cell.lifetime = 6
        cell.lifetimeRange = 1
        cell.scaleRange = 0
        cell.scaleSpeed = 0.13
        cell.alphaRange = 0
        cell.alphaSpeed = -1 / 6
        cell.color = CGColor(srgbRed: 1, green: 0.86, blue: 0.45, alpha: 1)
        cell.velocity = 12
        cell.velocityRange = 10
        cell.emissionRange = .pi * 2
        return cell
    }

    // MARK: Pictures

    /// 64 points square at two pixels a point; cells scale it down.
    private static func draw(_ body: (CGContext, CGRect) -> Void) -> CGImage? {
        let side = 128
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(context, CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    private static func radial(_ context: CGContext, at center: CGPoint, radius: CGFloat, _ stops: [(CGFloat, CGFloat)]) {
        let colors = stops.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0.1) } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: stops.map(\.0)) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    private static let glow = draw { context, box in
        radial(context, at: CGPoint(x: box.midX, y: box.midY), radius: box.width / 2, [(0, 1), (0.25, 0.75), (0.6, 0.18), (1, 0)])
    }

    /// Clear inside, a bright rim, and a spark of light at the upper left.
    private static let bubble = draw { context, box in
        let middle = CGPoint(x: box.midX, y: box.midY)
        radial(context, at: middle, radius: box.width / 2 - 2, [(0, 0.04), (0.7, 0.1), (0.9, 0.55), (0.96, 0.85), (1, 0)])
        radial(context, at: CGPoint(x: box.midX - 22, y: box.midY + 24), radius: 15, [(0, 0.95), (0.5, 0.5), (1, 0)])
    }
}
