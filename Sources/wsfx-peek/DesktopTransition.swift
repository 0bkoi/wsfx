import AppKit
import QuartzCore
import WSCore

/// A temporary, click-through picture of the departing workspace, below Peek.
final class DesktopTransition {
    /// Between `prepare` and `settled`, Rift's change events may be for an intermediate switch.
    private var pending = false
    private let panel: NSPanel
    private let windowSlide: WindowSlide
    private let picture = CALayer()
    private var revision = 0
    private var armed = false
    private var offset = CGPoint.zero
    private var duration = 0.16

    init(shots: WindowShots, grid: Grid, wallpaper: Wallpaper) {
        windowSlide = WindowSlide(shots: shots, grid: grid, wallpaper: wallpaper)
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        let view = NSView()
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.addSublayer(picture)
        panel.contentView = view
    }

    private func clear() {
        armed = false
        panel.orderOut(nil)
        picture.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = nil
        CATransaction.commit()
    }

    /// Shows the move from workspace `from` to `to`. `ready` is called once Rift may switch
    /// underneath, possibly never if a later call replaces this one. `carried` is a window
    /// moving along; it is in neither `source` nor `target`.
    func prepare(_ direction: Direction, from: Int, to: Int, source: [UInt32], target: [UInt32],
                 carried: UInt32?, deadline: Double?, ready: @escaping () -> Void) {
        pending = true
        // The way the content moves: towards a target on the left, it moves right.
        let vector: CGPoint = switch direction {
        case .left: CGPoint(x: 1, y: 0)
        case .right: CGPoint(x: -1, y: 0)
        case .up: CGPoint(x: 0, y: -1)
        case .down: CGPoint(x: 0, y: 1)
        }
        revision += 1
        let current = revision
        clear()
        let config = PeekSettings.load()
        guard config[.slide], let ms = config["transitionMs"], (40...500).contains(ms),
              let screen = NSScreen.main, let primary = NSScreen.screens.first else { windowSlide.cancel(); ready(); return }
        duration = ms / 1000
        let frame = workspaceArea(on: screen)
        let distance = min(max(config["transitionDistance"] ?? 96, 0), 400)
        offset = CGPoint(x: vector.x * distance, y: vector.y * distance)
        let rect = CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        if (config["windowSlideMs"] ?? 0) > 0 {
            windowSlide.begin(screen: screen, rect: rect, from: from, to: to, settings: config,
                              source: source, target: target, carried: carried, deadline: deadline, ready: ready)
            return
        }
        windowSlide.cancel()
        guard let displayID = DesktopCapture.displayID(for: screen) else { ready(); return }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        let id = CGWindowID(panel.windowNumber)
        let start = CACurrentMediaTime()
        let budget = config[.switchLead] / 1000
        Task(priority: .userInitiated) { @MainActor [weak self] in
            let image = await DesktopCapture.imageBelow(id, in: rect, displayID: displayID)
            guard let self else { return }
            guard self.revision == current else { return }
            let elapsed = CACurrentMediaTime() - start
            guard (deadline.map { ProcessInfo.processInfo.systemUptime < $0 } ?? (elapsed < budget)), let image else {
                self.clear()
                ready()
                debugLog("desktop transition skipped: capture late or unavailable")
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.picture.frame = CGRect(origin: .zero, size: frame.size)
            self.picture.contents = image
            CATransaction.commit()
            CATransaction.flush()
            self.armed = true
            ready()
            debugLog("desktop transition armed: capture \(Int(elapsed * 1000))ms")
        }
        // A lost event or failed switch must also release the overlay.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(budget, 0.16) + 0.12) {
            if self.revision == current { self.pending = false; self.release() }
        }
    }

    /// Fingers begin to drag the desktop away from workspace `index`.
    func beginDrag(from index: Int) {
        let config = PeekSettings.load()
        guard config.windowSlideEnabled, config.switchStyle == .slide, config[.dragFollow] > 0,
              let screen = NSScreen.main, let primary = NSScreen.screens.first else { return }
        let frame = workspaceArea(on: screen)
        windowSlide.beginDrag(screen: screen,
                              rect: CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height),
                              from: index, settings: config)
    }

    func drag(to cell: CGPoint) { windowSlide.drag(to: cell) }
    /// `returning`: no switch follows.
    func endDrag(returning: Bool) { windowSlide.endDrag(returning: returning) }
    /// Rift went elsewhere during the drag.
    func dropDrag() { windowSlide.dropDrag() }

    func slideTargetCheck() -> (Int) -> Void { windowSlide.targetCheck() }

    /// Rift has caught up with the last `prepare`, or failed to.
    func settled(success: Bool) {
        pending = false
        if success { release() }
        else { windowSlide.cancel(); clear() }
    }

    func release() {
        guard !pending else { return }
        windowSlide.confirm()
        guard panel.isVisible else { return }
        if !armed && picture.contents != nil { return } // already animating
        revision += 1
        let current = revision
        guard armed else { clear(); return }
        armed = false
        let slide = CABasicAnimation(keyPath: "transform.translation")
        slide.fromValue = NSValue(size: .zero)
        slide.toValue = NSValue(size: CGSize(width: offset.x, height: offset.y))
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [slide, fade]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        picture.add(group, forKey: "exit")
        debugLog("desktop transition release: \(Int(duration * 1000))ms")
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            if self.revision == current { self.clear() }
        }
    }
}
