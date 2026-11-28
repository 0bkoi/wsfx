import AppKit
import QuartzCore
import WSCore

/// All workspaces laid out as one canvas, like the grid itself: each cell holds its
/// windows' last captures at their Rift frames, cells are spaced by `slideGapPoints`,
/// and a switch moves the camera across it. A key press mid-slide simply turns the
/// camera toward the new cell, so any sequence of directions follows the real grid.
///
/// The panel draws the whole scene — wallpaper, desktop icons, then window captures —
/// so it replaces the real windows in one step and hands back in one step. Splitting
/// that across two windows doubled every shadow while both were up.
///
/// A window moved to the other workspace is drawn above the canvas, fixed to the screen,
/// and glides to wherever Rift puts it. It and the windows making room for it are drawn
/// as `WindowPicture`s, which can change size.
final class WindowSlide {
    private let panel: NSPanel
    private let shots: WindowShots
    private let recorder = SwitchRecorder()
    /// Screen-sized frame holding the same wallpaper image the desktop shows.
    private let backdrop = CALayer()
    private let wallpaperLayer = CALayer()
    private let iconLayer = CALayer()
    private var placement: WallpaperPlacement?
    private var wallpaperKey: String?
    private var icons: (area: CGRect, image: CGImage?)?
    private let grid: Grid
    private var refreshingIcons = false
    /// Canvas origin = top-left of workspace 0's area; moved as a whole.
    private let world = CALayer()
    private var windowLayers: [UInt32: CALayer] = [:]
    /// The window moving along.
    private var carried: UInt32?
    private var pictures: [UInt32: WindowPicture] = [:]
    /// Resized windows still to be captured again, by when their size last changed,
    /// and the ones being captured.
    private var stale: [UInt32: CFTimeInterval] = [:]
    private var capturing: Set<UInt32> = []
    /// Windows that have changed size: a background refresh may have caught them half drawn.
    private var resizing: Set<UInt32> = []
    /// Where real windows have been seen since a move re-tiled them; overrides Rift's cached frames.
    private var live: [UInt32: CGRect] = [:]
    /// When one of them last moved, or Rift confirmed; the handoff waits for a short rest.
    private var lastMoved: CFTimeInterval = 0
    private var cells: Set<Int> = []
    private var token: UUID?
    private var confirmed = false
    private var refreshedAfterConfirm = false
    private var visible = false
    private var sourceIndex = 0
    private var targetIndex = 0
    private var sourceIDs: [UInt32] = []
    private var targetIDs: [UInt32] = []
    /// Every window this slide has to see leave, turns included.
    private var departing: Set<UInt32> = []
    private var begunAt: CFTimeInterval = 0
    private var waitingOn = ""
    private var sinceBegin: Int { Int((CACurrentMediaTime() - begunAt) * 1000) }
    /// Workspace area and the visible part of it, in top-left based global coordinates.
    private var area = CGRect.zero
    private var crop = CGRect.zero
    private var viewport = CGRect.zero
    private var stride = CGSize.zero
    private var endTime: CFTimeInterval = 0
    /// The camera move in progress and when it started.
    private var motion: Motion?
    private var motionStart: CFTimeInterval = 0
    private var backingScale: CGFloat = 2

    init(shots: WindowShots, grid: Grid) {
        self.shots = shots
        self.grid = grid
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = .clear
        let view = NSView()
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        world.anchorPoint = .zero
        world.bounds = .zero
        backdrop.addSublayer(wallpaperLayer)
        for layer in [backdrop, iconLayer, world] {
            layer.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull()]
            view.layer?.addSublayer(layer)
        }
        wallpaperLayer.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        panel.contentView = view
        if let screen = NSScreen.main, let primary = NSScreen.screens.first {
            loadWallpaper(on: screen)
            let area = workspaceArea(on: screen)
            refreshIcons(in: CGRect(x: area.minX, y: primary.frame.maxY - area.maxY,
                                    width: area.width, height: area.height), on: screen)
        }
        shots.onUpdate.append { [weak self] _ in
            guard let self, self.visible else { return }
            self.layOut()
        }
    }

    // Finder draws the icons and labels into its own transparent desktop-level window.
    // Cache it independently so a capture never delays the outgoing application image.
    private func refreshIcons(in area: CGRect, on screen: NSScreen) {
        guard !refreshingIcons, let displayID = DesktopCapture.displayID(for: screen) else { return }
        refreshingIcons = true
        let scale = screen.backingScaleFactor
        Task(priority: .utility) { @MainActor [weak self] in
            let image = await DesktopCapture.iconsAndSlivers(in: area, displayID: displayID, scale: scale)
            self?.icons = (area, image)
            self?.refreshingIcons = false
        }
    }

    /// Decodes the wallpaper once, and again only after it changes.
    @discardableResult
    private func loadWallpaper(on screen: NSScreen) -> Bool {
        guard let info = WallpaperInfo.current() else { return false }
        let key = "\(info.path) \(info.scale)"
        if key == wallpaperKey { return true }
        guard let image = NSImage(contentsOfFile: info.path) else { return false }
        let new = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: CGFloat(info.scale))
        new.configure(wallpaperLayer, image: image, backingScale: screen.backingScaleFactor)
        placement = new
        wallpaperKey = key
        return true
    }

    func cancel() {
        token = nil
        visible = false
        panel.orderOut(nil)
        world.removeAllAnimations()
        wallpaperLayer.removeAllAnimations()
        for layer in windowLayers.values { layer.removeFromSuperlayer() }
        windowLayers = [:]
        carried = nil
        for picture in pictures.values { picture.layer.removeFromSuperlayer() }
        pictures = [:]
        stale = [:]
        capturing = []
        resizing = []
        live = [:]
        cells = []
        motion = nil
        shots.sharp = []
    }

    /// The desktop wallpaper shows in the margin around the panel: send it the same path.
    private func moveDesktopWallpaper(_ path: [CGPoint], duration: Double) {
        DistributedNotificationCenter.default().postNotificationName(
            .init("io.github.0bkoi.wsfx.wallpaper.follow"), object: nil,
            userInfo: ["path": path.flatMap { [Double($0.x), Double($0.y)] }, "duration": duration],
            deliverImmediately: true)
    }

    // MARK: Canvas geometry

    private func cell(_ index: Int) -> (col: Int, row: Int) { (index % grid.cols, index / grid.cols) }

    /// `world.position` that shows workspace `index` exactly where its real windows are.
    private func camera(_ index: Int) -> CGPoint {
        let (col, row) = cell(index)
        return CGPoint(x: -CGFloat(col) * stride.width - (crop.minX - area.minX),
                       y: viewport.height + CGFloat(row) * stride.height + (crop.minY - area.minY))
    }

    /// Fractional grid position the camera shows at `position`.
    private func gridPoint(_ position: CGPoint) -> CGPoint {
        CGPoint(x: (-position.x - (crop.minX - area.minX)) / stride.width,
                y: (position.y - viewport.height - (crop.minY - area.minY)) / stride.height)
    }

    /// Cells the camera can see anywhere between two positions.
    private func cells(between a: CGPoint, _ b: CGPoint) -> Set<Int> {
        let p = gridPoint(a), q = gridPoint(b)
        let cols = max(0, Int(floor(min(p.x, q.x))))...min(grid.cols - 1, Int(ceil(max(p.x, q.x))))
        let rows = max(0, Int(floor(min(p.y, q.y))))...min(grid.rows - 1, Int(ceil(max(p.y, q.y))))
        var out = Set<Int>()
        for r in rows { for c in cols { out.insert(r * grid.cols + c) } }
        return out
    }

    /// Places every captured window of the visible cells on the canvas.
    private func layOut() {
        var members = shots.layout()
        // Rift was queried for this switch; prefer its lists for the two ends of the slide.
        for id in sourceIDs { if let m = members[id] { members[id] = (m.frame, sourceIndex) } }
        for id in targetIDs { if let m = members[id] { members[id] = (m.frame, targetIndex) } }
        if let carried { members[carried] = nil }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var seen = Set<UInt32>()
        let ranks = WindowShots.stackingRanks()
        for (id, m) in members where cells.contains(m.workspace) {
            guard let shot = shots[id] else { continue }
            let rect = live[id] ?? windowRect(tile: m.frame, captured: shot.size)
            seen.insert(id)
            if carried != nil && targetIDs.contains(id) {
                windowLayers.removeValue(forKey: id)?.removeFromSuperlayer()
                let picture = picture(id, in: world)
                picture.layer.zPosition = ranks[id] ?? 0
                if !resizing.contains(id) { picture.show(shot.content, size: shot.size) }
                picture.place(canvasFrame(rect, workspace: m.workspace))
                continue
            }
            pictures.removeValue(forKey: id)?.layer.removeFromSuperlayer()
            let layer = windowLayers[id] ?? {
                let l = CALayer()
                l.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
                world.addSublayer(l)
                windowLayers[id] = l
                return l
            }()
            layer.contents = shot.image
            layer.zPosition = ranks[id] ?? 0
            layer.frame = canvasFrame(rect, shot: shot, workspace: m.workspace)
        }
        for (id, layer) in windowLayers where !seen.contains(id) {
            layer.removeFromSuperlayer()
            windowLayers[id] = nil
        }
        for (id, picture) in pictures where id != carried && !seen.contains(id) {
            picture.layer.removeFromSuperlayer()
            pictures[id] = nil
        }
        if let carried, let shot = shots[carried], let rect = live[carried], let root = panel.contentView?.layer {
            let picture = picture(carried, in: root)
            if !resizing.contains(carried) { picture.show(shot.content, size: shot.size) }
            picture.place(screenFrame(rect))
        }
        CATransaction.commit()
    }

    private func picture(_ id: UInt32, in parent: CALayer) -> WindowPicture {
        if let old = pictures[id] {
            if old.layer.superlayer !== parent { parent.addSublayer(old.layer) }
            return old
        }
        let new = WindowPicture()
        parent.addSublayer(new.layer)
        pictures[id] = new
        return new
    }

    /// Where a window body at `rect` on workspace `index` lies on the canvas.
    private func canvasFrame(_ rect: CGRect, workspace index: Int) -> CGRect {
        let (col, row) = cell(index)
        let x = rect.minX - area.minX + CGFloat(col) * stride.width
        let y = rect.minY - area.minY + CGFloat(row) * stride.height
        // Layers are bottom-left based: the canvas y axis points down, so it is negated.
        return CGRect(x: x, y: -(y + rect.height), width: rect.width, height: rect.height)
    }

    /// The same, shadow margins of its capture included.
    private func canvasFrame(_ rect: CGRect, shot: WindowShot, workspace index: Int) -> CGRect {
        let body = canvasFrame(rect, workspace: index)
        return CGRect(x: body.minX - shot.left, y: body.minY - shot.bottom,
                      width: body.width + shot.left + shot.right, height: body.height + shot.top + shot.bottom)
    }

    /// Where the carried window lies; it does not move with the canvas.
    private func screenFrame(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX - crop.minX, y: viewport.height - (rect.maxY - crop.minY),
               width: rect.width, height: rect.height)
    }

    // MARK: Following a re-tile

    /// A move changes the layout it lands in, and only the real windows say how. Watch
    /// them under the panel and move their pictures after them.
    private func follow(_ id: UUID, curve: [Double]) {
        guard token == id, let carried, let screen = NSScreen.screens.first else { return }
        let onScreen = CGRect(origin: .zero, size: screen.frame.size)
        let frames = shots.layout()
        let now = CACurrentMediaTime()
        for window in targetIDs + [carried] {
            // Parked windows have not arrived yet.
            guard let bounds = WindowShots.windowBounds(window), isShowing(bounds, on: onScreen),
                  let shot = shots[window] else { continue }
            guard let drawn = live[window] ?? frames[window].map({ windowRect(tile: $0.frame, captured: shot.size) })
            else { continue }
            let resized = abs(bounds.width - drawn.width) >= 1 || abs(bounds.height - drawn.height) >= 1
            if !resized, abs(bounds.minX - drawn.minX) < 1, abs(bounds.minY - drawn.minY) < 1 { continue }
            live[window] = bounds
            lastMoved = now
            if resized {
                stale[window] = now
                resizing.insert(window)
            }
            pictures[window]?.glide(to: window == carried ? screenFrame(bounds) : canvasFrame(bounds, workspace: targetIndex),
                                    duration: glideTime(), timing: timing(curve))
            endTime = max(endTime, now + glideTime())
        }
        // Give the app a moment to draw at its new size, then fetch that.
        for (window, since) in stale where now - since >= 0.04 && !capturing.contains(window) {
            recapture(window, token: id)
        }
        finishIfDone(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { self.follow(id, curve: curve) }
    }

    /// Resizing takes what is left of the slide, so both come to rest together.
    private func glideTime() -> Double { max(endTime - CACurrentMediaTime(), 0.16) }

    private func timing(_ curve: [Double]) -> CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: Float(curve[0]), Float(curve[1]), Float(curve[2]), Float(curve[3]))
    }

    private func recapture(_ window: UInt32, token id: UUID) {
        guard let size = live[window]?.size else { return }
        let asked = stale.removeValue(forKey: window)
        capturing.insert(window)
        let scale = backingScale, started = CACurrentMediaTime()
        Task(priority: .userInitiated) { @MainActor in
            let image = await WindowCapture.body(window, size: size, scale: scale)
            let took = Int((CACurrentMediaTime() - started) * 1000)
            guard self.token == id else {
                debugLog("window slide redraw id=\(window) \(took)ms, too late")
                return
            }
            self.capturing.remove(window)
            debugLog("window slide redraw id=\(window) \(took)ms\(image == nil ? " failed" : "")")
            // Resized again meanwhile: the newer size is asked for next.
            if let image, self.stale[window] == nil || asked == nil {
                self.pictures[window]?.fade(to: image, size: size, duration: max(self.endTime - CACurrentMediaTime(), 0.08))
                self.endTime = max(self.endTime, CACurrentMediaTime() + 0.08)
            }
        }
    }

    // MARK: Switching

    func begin(screen: NSScreen, rect: CGRect, from: Int, to index: Int, settings: PeekSettings,
               source: [UInt32], target: [UInt32], carried window: UInt32?, deadline: Double?,
               ready: @escaping () -> Void) {
        // A turn can only reuse the canvas if the same window (or none) is coming along.
        let continuing = visible && panel.isVisible && window == carried
        // Position as drawn, so a turn never jumps; the speed comes from the move's own math,
        // whose clock runs a few ms off the render server's.
        let elapsed = CACurrentMediaTime() - motionStart
        let current = world.presentation()?.position ?? world.position
        let speed = motion?.velocity(at: elapsed) ?? .zero
        if !continuing { cancel() }
        let id = UUID()
        token = id
        begunAt = CACurrentMediaTime()
        waitingOn = ""
        confirmed = false
        refreshedAfterConfirm = false
        let frame = CGRect(x: rect.minX, y: (NSScreen.screens.first ?? screen).frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        // Outer gaps are measured from the usable screen, before SketchyBar
        // further clips the top. Keep these margins live on both slide axes.
        let inset = min(60, max(0, settings["slideOuterGapPoints"] ?? 10))
        let newViewport = frame.intersection(screen.visibleFrame.insetBy(dx: inset, dy: inset))
        guard !newViewport.isEmpty else { cancel(); ready(); return }
        // Without the wallpaper there is nothing to hide the real windows behind.
        guard loadWallpaper(on: screen) else {
            cancel()
            ready()
            debugLog("window slide skipped: no wallpaper")
            return
        }
        placement?.moves = settings[.parallax]
        // Mid-slide the canvas stays as it is; only the camera's destination changes.
        if !continuing {
            viewport = newViewport
            area = rect
            crop = CGRect(x: viewport.minX, y: rect.minY + frame.maxY - viewport.maxY,
                          width: viewport.width, height: viewport.height)
            let spacing = settings[.slideGap]
            stride = CGSize(width: viewport.width + spacing, height: viewport.height + spacing)
            panel.setFrame(viewport, display: true)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdrop.frame = CGRect(origin: CGPoint(x: screen.frame.minX - viewport.minX, y: screen.frame.minY - viewport.minY),
                                    size: screen.frame.size)
            iconLayer.frame = CGRect(x: frame.minX - viewport.minX, y: frame.minY - viewport.minY,
                                     width: frame.width, height: frame.height)
            iconLayer.contentsScale = screen.backingScaleFactor
            iconLayer.contents = icons.flatMap { $0.area == rect ? $0.image : nil }
            CATransaction.commit()
        }
        sourceIndex = continuing ? targetIndex : from
        targetIndex = index
        sourceIDs = continuing ? [] : source
        departing = departingWindows(previous: departing, previousTarget: targetIDs, source: source,
                                     target: target, continuing: continuing)
        targetIDs = target
        if !continuing, let window, let bounds = WindowShots.windowBounds(window) {
            carried = window
            live[window] = bounds
        }
        let along = carried.map { [$0] } ?? []
        // What has to be on screen before the picture can replace it.
        let outgoing = source + along
        lastMoved = begunAt
        backingScale = screen.backingScaleFactor
        let scale = backingScale
        shots.sharp = Set(sourceIDs + targetIDs + along)
        let base = settings[.slideMs] / 1000
        let start = continuing ? current : camera(sourceIndex)
        let end = camera(index)
        let curve = settings.curve(SlideCurve.key, fallback: SlideCurve.fallback)
        let next = continuing
            ? Motion.turn(from: start, to: end, duration: base, velocity: speed, curve: curve)
            : Motion(from: start, to: end, duration: base, curve: curve)
        let duration = next.duration
        if settings[.recordWindowMoves] {
            recorder.record(Array(Set(source + target + along)).filter { $0 != 0 }, seconds: duration + 1,
                            label: "\(sourceIndex) -> \(index)")
        }

        let began = begunAt
        func run() {
            guard let placement else { return }
            let path = next.samples()
            // A reversal travels a little past its start before turning back.
            for point in path { cells.formUnion(self.cells(between: point, end)) }
            layOut()
            let onGrid = path.map { gridPoint($0) }
            let behind = onGrid.map { placement.position(column: $0.x, row: $0.y) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, points, key) in [(world, path, "camera"), (wallpaperLayer, behind, "parallax")] {
                layer.position = points[points.count - 1]
                let animation = CAKeyframeAnimation(keyPath: "position")
                animation.values = points.map { NSValue(point: $0) }
                animation.duration = duration
                layer.add(animation, forKey: key)
            }
            CATransaction.commit()
            CATransaction.flush()
            motion = next
            motionStart = CACurrentMediaTime()
            endTime = motionStart + duration
            moveDesktopWallpaper(onGrid, duration: duration)
            if visible {
                ready()
            } else {
                panel.orderFrontRegardless()
                CATransaction.flush()
                visible = true
                // Give WindowServer a frame to show the panel before the switch happens under it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.017) {
                    if self.token == id { ready() }
                }
            }
            // Hidden windows keep their last buffer; pick up anything newer for the target.
            follow(id, curve: curve)
            let missing = target.filter { shots[$0] == nil }
            if !missing.isEmpty {
                shots.refresh(missing, scale: scale, accept: { self.token == id && !self.confirmed })
            }
            // Finder and parked-edge updates are for the next slide. Let the keypress
            // finish before asking WindowServer for two more high-resolution images.
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.5) {
                if self.begunAt == began && !self.visible { self.refreshIcons(in: rect, on: screen) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { self.finishIfDone(id) }
        }

        let t0 = CACurrentMediaTime()
        let budget = settings[.switchLead] / 1000
        if continuing {
            run()
            debugLog("window slide retarget -> \(index)")
        } else if outgoing.allSatisfy({ id in
            guard let shot = shots[id] else { return false }
            return settings[.startFromOldCapture] || ProcessInfo.processInfo.systemUptime - shot.capturedAt <= 2
        }) {
            // On quick revisits the latest cache also covers an empty source.
            // An idle workspace may have changed since its last snapshot.
            // Present recent snapshots first so ScreenCaptureKit and
            // WindowServer are not servicing a new capture while we arm the overlay.
            let age = outgoing.compactMap { shots[$0]?.capturedAt }.min()
                .map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
            run()
            if !outgoing.isEmpty {
                shots.refresh(outgoing, scale: scale, accept: { self.token == id }) { new in
                    debugLog("window slide fresh source +\(self.sinceBegin)ms \(new.count)/\(outgoing.count)")
                }
            }
            debugLog("window slide started from cache" + (age > 2 ? ", old \(Int(age))s" : ""))
        } else {
            let expires = deadline ?? (ProcessInfo.processInfo.systemUptime + budget)
            WindowShots.capture(outgoing, scale: scale) { fresh in
                guard self.token == id else { return }
                guard !self.confirmed, ProcessInfo.processInfo.systemUptime < expires,
                      outgoing.allSatisfy({ fresh[$0] != nil }) else {
                    self.cancel()
                    ready()
                    debugLog("window slide skipped: outgoing capture late or unavailable")
                    return
                }
                self.shots.store(fresh)
                run()
                debugLog("window slide \(self.sourceIndex) -> \(index) outgoing capture \(Int((CACurrentMediaTime() - t0) * 1000))ms")
            }
        }
        // Includes a bounded wait for the workspace change notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + budget + duration + 0.6) {
            if self.token == id { self.cancel() }
        }
    }

    /// Rift has switched: the target's real windows are on screen, under the panel.
    func confirm() {
        guard let id = token, !confirmed else { return }
        confirmed = true
        lastMoved = CACurrentMediaTime()
        debugLog("window slide confirmed +\(sinceBegin)ms")
        guard visible else {
            debugLog("window slide skipped: switched before the animation was ready")
            cancel()
            return
        }
        // A window still being resized takes about a second to capture, so a move
        // hands back on what the real windows do (see `follow`) instead.
        if carried == nil { refreshTarget(token: id) }
    }

    /// Windows coming back on screen may still show a stale or blank buffer (terminals
    /// pause drawing while hidden). Keep recapturing them until the slide ends.
    private func refreshTarget(token id: UUID) {
        shots.refresh(targetIDs, scale: backingScale, accept: { self.token == id }) { _ in
            guard self.token == id else { return }
            self.refreshedAfterConfirm = true
            self.finishIfDone(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.033) {
                if self.token == id { self.refreshTarget(token: id) }
            }
        }
    }

    /// Call when Rift reports a workspace change; hand the result the active index once
    /// queried. A jump made by other means (number key, bar click) leaves this slide
    /// waiting for windows that will never arrive, so drop it. The token is taken now:
    /// an answer that outlives its slide is ignored.
    func targetCheck() -> (Int) -> Void {
        let asked = token
        return { active in
            guard let asked, self.token == asked,
                  shouldDropSlide(confirmed: self.confirmed, active: active, target: self.targetIndex) else { return }
            debugLog("window slide dropped: now on \(active), not \(self.targetIndex)")
            self.cancel()
        }
    }

    private func finishIfDone(_ id: UUID) {
        // A re-tiled window may move more than once: a move waits for them to rest.
        // It also gives the redrawn captures a while to arrive, but not for ever.
        let rest = CACurrentMediaTime() - lastMoved
        let settled = carried == nil ? refreshedAfterConfirm
            : rest >= 0.1 && (stale.isEmpty && capturing.isEmpty || rest >= 0.3)
        guard token == id, confirmed, settled, CACurrentMediaTime() >= endTime - 0.001 else { return }
        // The refresh loop (or `follow`) asks again while the windows are still moving.
        if let screen = NSScreen.screens.first {
            // A closed window has no bounds and is not waited for.
            let inPlace = windowsInPlace(arriving: (targetIDs + (carried.map { [$0] } ?? [])).compactMap { WindowShots.windowBounds($0) },
                                         departing: departing.compactMap { WindowShots.windowBounds($0) },
                                         screen: CGRect(origin: .zero, size: screen.frame.size))
            let late = CACurrentMediaTime() - endTime
            if !inPlace {
                let area = CGRect(origin: .zero, size: screen.frame.size)
                let missing = targetIDs.filter { WindowShots.windowBounds($0).map { !isShowing($0, on: area) } ?? false }
                let lingering = departing.filter { WindowShots.windowBounds($0).map { isShowing($0, on: area) } ?? false }
                let now = "not arrived=\(missing) not left=\(lingering)"
                if now != waitingOn {
                    waitingOn = now
                    debugLog("window slide waiting +\(sinceBegin)ms \(now)")
                }
            }
            if handoff(inPlace: inPlace, secondsAfterEnd: late) == .wait { return }
            debugLog("window slide handoff after \(Int(late * 1000))ms\(inPlace ? "" : " windows NOT in place")")
        }
        cancel()
    }
}
