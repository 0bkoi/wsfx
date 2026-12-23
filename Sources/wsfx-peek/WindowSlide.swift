import AppKit
import QuartzCore
import WSCore

/// The stage of a workspace switch: a panel over everything below the bar that fills a
/// page per workspace with its windows' last captures, hands the pages to a `SwitchEffect`
/// to move, and gives the screen back once Rift's real windows are in place.
///
/// The panel draws the whole scene — wallpaper, desktop icons and widgets, then window captures —
/// so it replaces the real windows in one step and hands back in one step. Splitting
/// that across two windows doubled every shadow while both were up. It reaches the
/// screen's edges (the Dock stays above it): whatever of the real screen showed beside
/// it would move on another clock than the pictures.
///
/// A window moved to the other workspace is drawn above the pages, fixed to the screen,
/// and glides to wherever Rift puts it. It and the windows making room for it are drawn
/// as `WindowPicture`s, which can change size.
final class WindowSlide {
    private let panel: NSPanel
    private let shots: WindowShots
    private let recorder = SwitchRecorder()
    /// Screen-sized frame holding this panel's view of the wallpaper.
    private let backdrop = CALayer()
    private let iconLayer = CALayer()
    private var icons: (area: CGRect, image: CGImage?)?
    private let widgetLayer = CALayer()
    private var widgets: (area: CGRect, image: CGImage?)?
    private var refreshingWidgets = false
    private let wallpaper: Wallpaper
    private var effect: SwitchEffect
    private var style = SwitchStyle.slide
    private let grid: Grid
    private var refreshingIcons = false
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
    /// What the panel covers: in screen coordinates, and the same top-left based.
    private var viewport = CGRect.zero
    private var crop = CGRect.zero
    private var endTime: CFTimeInterval = 0
    /// Set while fingers hold the camera, until a switch takes over or it goes back.
    private var drag: DragCamera?
    private var backingScale: CGFloat = 2

    init(shots: WindowShots, grid: Grid, wallpaper: Wallpaper) {
        self.wallpaper = wallpaper
        self.shots = shots
        effect = SlideEffect(grid: grid)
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
        if let view = wallpaper.makeView() { backdrop.addSublayer(view) }
        for layer in [backdrop, iconLayer, widgetLayer, effect.root] {
            layer.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull()]
            view.layer?.addSublayer(layer)
        }
        panel.contentView = view
        if let screen = NSScreen.main, let primary = NSScreen.screens.first {
            let area = coverage(of: screen, below: workspaceArea(on: screen).maxY, primary: primary).crop
            refreshIcons(in: area, on: screen)
            refreshWidgets(in: area, on: screen)
        }
        shots.onUpdate.append { [weak self] _ in
            guard let self, self.visible else { return }
            self.layOut()
        }
    }

    /// Takes up the effect from the settings, between switches.
    private func choose(_ wanted: SwitchStyle) {
        guard wanted != style else { return }
        let new = makeEffect(wanted, grid: grid)
        new.root.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull()]
        panel.contentView?.layer?.replaceSublayer(effect.root, with: new.root)
        effect = new
        style = wanted
    }

    /// The whole screen up to `top`, where the bar or menu bar starts: in screen
    /// coordinates, and top-left based as window frames are.
    private func coverage(of screen: NSScreen, below top: CGFloat, primary: NSScreen) -> (viewport: CGRect, crop: CGRect) {
        let full = screen.frame
        let viewport = CGRect(x: full.minX, y: full.minY, width: full.width, height: top - full.minY)
        return (viewport, CGRect(x: viewport.minX, y: primary.frame.maxY - top,
                                 width: viewport.width, height: viewport.height))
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

    /// Widgets change by themselves, a clock for one, and the wallpaper shows through them.
    /// So the last picture only starts a slide, and one taken now replaces it.
    private func refreshWidgets(in area: CGRect, on screen: NSScreen) {
        guard !refreshingWidgets, let displayID = DesktopCapture.displayID(for: screen) else { return }
        refreshingWidgets = true
        let scale = screen.backingScaleFactor
        Task(priority: .userInitiated) { @MainActor [weak self] in
            let image = await DesktopCapture.widgets(in: area, displayID: displayID, scale: scale)
            guard let self else { return }
            self.refreshingWidgets = false
            self.widgets = (area, image)
            if area == self.crop { self.widgetLayer.contents = image }
        }
    }

    func cancel() {
        token = nil
        drag = nil
        visible = false
        panel.orderOut(nil)
        wallpaper.endSlide()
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
        effect.reset()
        shots.sharp = []
    }

    // MARK: Pages

    /// Places every captured window of the visible workspaces on its page.
    private func layOut() {
        var members = shots.layout()
        // Rift was queried for this switch; prefer its lists for the two ends of the slide.
        for id in sourceIDs { if let m = members[id] { members[id] = (m.frame, sourceIndex) } }
        for id in targetIDs { if let m = members[id] { members[id] = (m.frame, targetIndex) } }
        if let carried { members[carried] = nil }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var seen = Set<UInt32>()
        // Columns scrolled off a workspace lie where its neighbour is drawn: a page with
        // any is cut to the screen. Others keep the shadows that reach past it.
        var overflowing = Set<Int>()
        let stage = CGRect(origin: .zero, size: viewport.size)
        let ranks = WindowShots.stackingRanks()
        for (id, m) in members where cells.contains(m.workspace) {
            guard let shot = shots[id] else { continue }
            let rect = live[id] ?? windowRect(tile: m.frame, captured: shot.size)
            let placed = frame(of: rect)
            if placed.minX < stage.minX || placed.maxX > stage.maxX {
                overflowing.insert(m.workspace)
                // Rift leaves a point of a hidden column showing.
                if placed.intersection(stage).width <= 3 { continue }
            }
            seen.insert(id)
            if carried != nil && targetIDs.contains(id) {
                windowLayers.removeValue(forKey: id)?.removeFromSuperlayer()
                let picture = picture(id, in: effect.page(m.workspace))
                picture.layer.zPosition = ranks[id] ?? 0
                // The carried window takes the focus.
                picture.focused = false
                if !resizing.contains(id) { picture.show(shot.content, size: shot.size) }
                picture.place(frame(of: rect))
                continue
            }
            pictures.removeValue(forKey: id)?.layer.removeFromSuperlayer()
            let layer = windowLayers[id] ?? {
                let l = CALayer()
                l.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
                windowLayers[id] = l
                return l
            }()
            // A moved window changes pages.
            let page = effect.page(m.workspace)
            if layer.superlayer !== page { page.addSublayer(layer) }
            layer.zPosition = ranks[id] ?? 0
            layer.frame = frame(of: rect)
            draw(shot, in: layer, shadow: WindowShadow.of(focused: shots.isFocused(id, on: m.workspace)))
        }
        for index in cells { effect.page(index).masksToBounds = overflowing.contains(index) }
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
            picture.focused = true
            if !resizing.contains(carried) { picture.show(shot.content, size: shot.size) }
            picture.place(frame(of: rect))
        }
        CATransaction.commit()
    }

    /// The window's capture over its shadow, and its border, if it has one, underneath
    /// both: JankyBorders draws below the window, which hides the inner part of the ring.
    private func draw(_ shot: WindowShot, in layer: CALayer, shadow: WindowShadow?) {
        if layer.sublayers == nil {
            for _ in 0..<3 {
                let part = CALayer()
                part.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
                layer.addSublayer(part)
            }
        }
        guard let parts = layer.sublayers else { return }
        let (ring, shade, body) = (parts[0], parts[1], parts[2])
        let frame = CGRect(origin: .zero, size: layer.bounds.size)
        body.contents = shot.content
        body.frame = frame
        if let shadow { shadow.apply(to: shade, around: frame) } else { shade.contents = nil }
        ring.contents = shot.border?.image
        let outset = shot.border?.outset ?? 0
        ring.frame = frame.insetBy(dx: -outset, dy: -outset)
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

    /// Where a window body at `rect` lies on its page, which is also where it lies on the
    /// panel: layers are bottom-left based, window frames are not.
    private func frame(of rect: CGRect) -> CGRect {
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
            pictures[window]?.glide(to: frame(of: bounds), duration: glideTime(), timing: timing(curve))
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
            let image = await WindowCapture.body(window, scale: scale)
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

    /// Sizes the panel and puts the backdrop in. False, with everything dropped, if it cannot.
    private func setStage(on screen: NSScreen, rect: CGRect, settings: PeekSettings, continuing: Bool) -> Bool {
        let primary = NSScreen.screens.first ?? screen
        let covered = coverage(of: screen, below: primary.frame.maxY - rect.minY, primary: primary)
        guard !covered.viewport.isEmpty else { cancel(); return false }
        // Without the wallpaper there is nothing to hide the real windows behind.
        guard wallpaper.prepareSlide() else {
            cancel()
            debugLog("window slide skipped: no wallpaper")
            return false
        }
        backingScale = screen.backingScaleFactor
        // Mid-move the stage stays as it is; only the effect's destination changes.
        guard !continuing else { return true }
        (viewport, crop) = covered
        choose(settings.switchStyle)
        effect.setUp(pageSize: viewport.size, settings: settings)
        panel.setFrame(viewport, display: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = CGRect(origin: CGPoint(x: screen.frame.minX - viewport.minX, y: screen.frame.minY - viewport.minY),
                                size: screen.frame.size)
        iconLayer.frame = CGRect(origin: .zero, size: viewport.size)
        iconLayer.contentsScale = screen.backingScaleFactor
        iconLayer.contents = icons.flatMap { $0.area == crop ? $0.image : nil }
        widgetLayer.frame = iconLayer.frame
        widgetLayer.contentsScale = screen.backingScaleFactor
        widgetLayer.contents = widgets.flatMap { $0.area == crop ? $0.image : nil }
        CATransaction.commit()
        refreshWidgets(in: crop, on: screen)
        return true
    }

    func begin(screen: NSScreen, rect: CGRect, from: Int, to index: Int, settings: PeekSettings,
               source: [UInt32], target: [UInt32], carried window: UInt32?, deadline: Double?,
               ready: @escaping () -> Void) {
        // A turn can only reuse the canvas if the same window (or none) is coming along.
        let continuing = visible && panel.isVisible && window == carried
        if !continuing { cancel() }
        let id = UUID()
        token = id
        drag = nil
        begunAt = CACurrentMediaTime()
        waitingOn = ""
        confirmed = false
        refreshedAfterConfirm = false
        guard setStage(on: screen, rect: rect, settings: settings, continuing: continuing) else { ready(); return }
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
        let scale = backingScale
        shots.sharp = Set(sourceIDs + targetIDs + along)
        let plan = effect.plan(from: sourceIndex, to: index, continuing: continuing, settings: settings)
        let duration = plan.duration
        // A re-tiled window glides on the slide's curve.
        let curve = settings.curve(style.curveKey, fallback: style.curveFallback)
        if settings[.recordWindowMoves] {
            recorder.record(Array(Set(source + target + along)).filter { $0 != 0 }, seconds: duration + 1,
                            label: "\(sourceIndex) -> \(index)")
        }

        let began = begunAt
        let covering = crop
        func run() {
            cells.formUnion(plan.visible)
            layOut()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            effect.run()
            wallpaper.slide(to: index, through: plan.wallpaperPath, duration: duration)
            CATransaction.commit()
            CATransaction.flush()
            endTime = CACurrentMediaTime() + duration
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
                guard self.begunAt == began, !self.visible else { return }
                self.refreshIcons(in: covering, on: screen)
                self.refreshWidgets(in: covering, on: screen)
            }
            // Once more with the wallpaper about where it stops, so that nothing changes
            // when the real ones show again.
            DispatchQueue.main.asyncAfter(deadline: .now() + duration * 0.8) {
                if self.token == id { self.refreshWidgets(in: covering, on: screen) }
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
            // Present recent snapshots first so WindowServer is not
            // servicing a new capture while we arm the overlay.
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
            guard self.token == id else { return }
            debugLog("window slide timed out: confirmed=\(self.confirmed) refreshed=\(self.refreshedAfterConfirm)")
            self.cancel()
        }
    }

    // MARK: Dragging

    /// Fingers take hold of the camera at workspace `index`. Nothing is switched: on release
    /// `begin` goes on from wherever the camera is, or `endDrag` takes it back.
    func beginDrag(screen: NSScreen, rect: CGRect, from index: Int, settings: PeekSettings) {
        let continuing = visible && panel.isVisible && carried == nil && style == .slide
        if !continuing { cancel() }
        let id = UUID()
        token = id
        begunAt = CACurrentMediaTime()
        // There is no switch to wait for, and Rift's late news of the last one means nothing here.
        confirmed = true
        guard setStage(on: screen, rect: rect, settings: settings, continuing: continuing) else { return }
        let windows = windowIDs(on: [index])
        departing = departingWindows(previous: departing, previousTarget: targetIDs, source: [],
                                     target: windows, continuing: continuing)
        (sourceIndex, targetIndex, sourceIDs, targetIDs) = (index, index, [], windows)
        shots.sharp = Set(windows)
        let cell = CGPoint(x: index % grid.cols, y: index / grid.cols)
        drag = DragCamera(origin: cell, follow: settings[.dragFollow] / 100)
        if continuing {
            pickUp(from: (effect as? SlideEffect)?.shown ?? cell)
            return
        }
        // The picture replaces the real windows, so it has to show them as they are now.
        WindowShots.capture(windows, scale: backingScale) { fresh in
            guard self.token == id, self.drag != nil else { return }
            guard windows.allSatisfy({ fresh[$0] != nil }) else {
                debugLog("drag picture skipped: capture unavailable")
                self.cancel()
                return
            }
            self.shots.store(fresh)
            self.pickUp(from: cell)
            self.panel.orderFrontRegardless()
            self.visible = true
            debugLog("drag picture up +\(self.sinceBegin)ms")
        }
    }

    private func windowIDs(on workspaces: Set<Int>) -> [UInt32] {
        let screen = NSScreen.screens.first.map { CGRect(origin: .zero, size: $0.frame.size) }
        return shots.workspaces.filter { workspaces.contains($0.index) }.flatMap { workspace -> [UInt32] in
            screen.map { onScreenWindows(in: workspace, on: $0) }
                ?? workspace.windows.map(\.windowID).filter { $0 != 0 }
        }
    }

    private func pickUp(from cell: CGPoint) {
        drag?.pickUp(from: cell, at: CACurrentMediaTime())
        placeCamera()
    }

    /// The fingers are over `cell`, a fractional column and row.
    func drag(to cell: CGPoint) {
        guard drag != nil else { return }
        drag?.fingers = cell
        if visible { placeCamera() }
    }

    private func placeCamera() {
        guard let drag, let slide = effect as? SlideEffect, let id = token else { return }
        let cell = drag.position(at: CACurrentMediaTime())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let new = slide.place(at: cell).subtracting(cells)
        wallpaper.drag(to: cell, from: targetIndex)
        if !new.isEmpty {
            cells.formUnion(new)
            layOut()
        }
        CATransaction.commit()
        // Workspaces off screen are cached at 1x: show that, and swap in sharp ones.
        let coming = windowIDs(on: new).filter { !shots.sharp.contains($0) }
        guard !coming.isEmpty else { return }
        shots.sharp.formUnion(coming)
        shots.refresh(coming, scale: backingScale, accept: { self.token == id })
    }

    func endDrag(returning: Bool) {
        guard drag != nil, let id = token else { return }
        guard visible else { cancel(); return }
        if returning { goBack(); return }
        // The switch normally takes over within a few ms. If it was dropped, do not stay up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard self.token == id, self.drag != nil else { return }
            debugLog("drag picture: no switch followed")
            self.goBack()
        }
    }

    func dropDrag() { if drag != nil { cancel() } }

    /// Nothing was switched, so the real windows are where the camera returns to.
    private func goBack() {
        drag = nil
        let id = UUID()
        token = id
        let plan = effect.plan(from: targetIndex, to: targetIndex, continuing: true, settings: PeekSettings.load())
        cells.formUnion(plan.visible)
        layOut()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effect.run()
        wallpaper.slide(to: targetIndex, through: plan.wallpaperPath, duration: plan.duration)
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + plan.duration) {
            if self.token == id { self.cancel() }
        }
    }

    // MARK: Handing back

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
        if carried == nil {
            refreshTarget(token: id)
            let rest = max(endTime - CACurrentMediaTime(), 0) + patience
            DispatchQueue.main.asyncAfter(deadline: .now() + rest) { self.stopWaiting(id) }
        }
    }

    /// How long past the animation the handoff waits for a fresh capture. A capture now
    /// and then takes far longer, and the real windows are underneath by then.
    private let patience = 0.35

    /// No capture came in time: keep asking on a clock, as the refresh loop is stuck in it.
    private func stopWaiting(_ id: UUID) {
        guard token == id else { return }
        finishIfDone(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.033) { self.stopWaiting(id) }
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
        // `lastMoved` is when Rift confirmed, which may be after the animation ended.
        let waitedLongEnough = CACurrentMediaTime() - max(endTime, lastMoved) >= patience - 0.001
        let settled = carried == nil ? refreshedAfterConfirm || waitedLongEnough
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
            debugLog("window slide handoff after \(Int(late * 1000))ms\(inPlace ? "" : " windows NOT in place")\(carried == nil && !refreshedAfterConfirm ? " without a fresh capture" : "")")
        }
        cancel()
    }
}
