import AppKit
import QuartzCore
import WSCore

/// The overview of the workspace grid that appears briefly on each switch.
final class PeekWindow {
    private let window: NSPanel
    /// Blur and drawing move together: the blur is a view, so a bump moves this view's frame.
    private let body: NSView
    private let root = CALayer()
    private var wallpaperPath: String?
    private let grid: Grid
    private let hold: Double
    private let screen: NSScreen
    private var cells: [CALayer] = []
    private var tracks: [Int: (rail: CALayer, thumb: CALayer)] = [:]
    private(set) var pinned = false
    private var dragging = false
    private var fadeOut: DispatchWorkItem?

    /// Same aspect as the screen, so thumbnails are not squashed.
    private let cell: CGSize
    private let shots: WindowShots
    private let wallpaper: Wallpaper
    var displaySize: CGSize { screen.frame.size }
    private let gap: CGFloat = 8
    private let pad: CGFloat = 16
    private let margin: CGFloat = 20
    private var icons: [String: NSImage] = [:]
    private let highlight = CALayer()
    private var windowLayers: [UInt32: CALayer] = [:]
    /// Newer pictures for the overview alone. They stay out of `shots`, where a capture of
    /// a parked window would replace the one the slide draws with its shadow and sharpness.
    private var thumbnails: [UInt32: (image: CGImage, takenAt: TimeInterval)] = [:]
    private var thumbnailsAskedAt: TimeInterval = 0
    private var hostMarks: [UInt32: CALayer] = [:]
    private var iconLayers: [UInt32: CALayer] = [:]
    private let blur = NSVisualEffectView()
    private var colors: PanelColors?
    private var accent = NSColor.controlAccentColor
    /// Laid thinly over the background for edges and cells: white on dark, black on light.
    private var ink = NSColor.white

    init(screen: NSScreen, grid: Grid, hold: Double, shots: WindowShots, wallpaper: Wallpaper) {
        self.wallpaper = wallpaper
        self.shots = shots
        self.screen = screen
        self.grid = grid
        self.hold = hold
        cell = CGSize(width: 112, height: (112 * screen.frame.height / screen.frame.width).rounded())
        let w = CGFloat(grid.cols) * cell.width + CGFloat(grid.cols - 1) * gap + pad * 2
        let h = CGFloat(grid.rows) * cell.height + CGFloat(grid.rows - 1) * gap + pad * 2
        // The window is larger than the panel so a bump has room to move without being clipped.
        let frame = NSRect(x: screen.frame.midX - w / 2 - margin, y: screen.frame.midY - h / 2 - margin,
                           width: w + margin * 2, height: h + margin * 2)
        window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false, screen: screen)
        // Above workspace slides but below Rift Overview, even while Peek is pinned.
        window.level = .modalPanel
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.alphaValue = 0

        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        body = NSView(frame: view.bounds.insetBy(dx: margin, dy: margin))
        blur.frame = body.bounds
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        // A mask image is what rounds a behind-window blur (and the window shadow with it).
        let radius: CGFloat = 14, side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        blur.maskImage = mask
        body.addSubview(blur)
        let canvas = NSView(frame: body.bounds)
        canvas.layer = root
        canvas.wantsLayer = true
        root.cornerRadius = radius
        root.borderWidth = 1
        body.addSubview(canvas)
        view.addSubview(body)
        window.contentView = view

        for i in 0..<(grid.cols * grid.rows) {
            let l = CALayer()
            let col = i % grid.cols, row = i / grid.cols
            l.frame = CGRect(x: pad + CGFloat(col) * (cell.width + gap),
                             y: h - pad - cell.height - CGFloat(row) * (cell.height + gap),
                             width: cell.width, height: cell.height)
            l.cornerRadius = 6
            l.masksToBounds = true
            l.contentsGravity = .resize
            root.addSublayer(l)
            cells.append(l)
        }

        highlight.cornerRadius = 6
        highlight.borderWidth = 2
        highlight.isHidden = true
        root.addSublayer(highlight)
        applyColors()
    }

    /// Takes the colors from the settings file, if they changed.
    private func applyColors() {
        let new = PeekSettings.load().colors
        guard new != colors else { return }
        colors = new
        accent = NSColor(new.accent)
        ink = new.isLight ? .black : .white
        blur.appearance = NSAppearance(named: new.isLight ? .aqua : .darkAqua)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.backgroundColor = (new.background.map { NSColor($0) } ?? NSColor(white: 0.04, alpha: 1)).withAlphaComponent(0.55).cgColor
        root.borderColor = ink.withAlphaComponent(0.16).cgColor
        highlight.borderColor = accent.cgColor
        highlight.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        cells.forEach { $0.backgroundColor = ink.withAlphaComponent(0.06).cgColor }
        CATransaction.commit()
    }

    /// Moves `layer` to `frame`, sliding from wherever it currently is drawn.
    private func slide(_ layer: CALayer, to frame: CGRect, animated: Bool) {
        // Already heading there (e.g. the preview moved it before Rift's answer arrived):
        // re-adding the animation would reset its velocity.
        if layer.frame == frame { return }
        let from = layer.presentation() ?? layer
        let fromPos = from.position, fromSize = from.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = frame
        CATransaction.commit()
        guard animated, fromPos != layer.position || fromSize != layer.bounds.size else { return }
        if layer === highlight {
            let settings = HighlightSpring.load()
            let move = CASpringAnimation(keyPath: "position")
            move.fromValue = NSValue(point: fromPos)
            move.toValue = NSValue(point: layer.position)
            move.mass = 1
            let frequency = sqrt(320.0) * settings.speed
            move.stiffness = frequency * frequency
            move.damping = 2 * frequency * settings.dampingRatio
            move.duration = move.settlingDuration
            layer.add(move, forKey: "slide.position")
            return
        }
        for (key, a, b) in [("position", NSValue(point: fromPos), NSValue(point: layer.position)),
                            ("bounds.size", NSValue(size: fromSize), NSValue(size: layer.bounds.size))] {
            // Damping ratio ~0.8: one small overshoot, then settles.
            let anim = CASpringAnimation(keyPath: key)
            anim.fromValue = a
            anim.toValue = b
            anim.mass = 1
            anim.stiffness = 320
            anim.damping = 29
            anim.duration = anim.settlingDuration
            layer.add(anim, forKey: "slide." + key)
        }
    }

    /// Each cell shows the part of the wallpaper its workspace shows, dimmed.
    private func updateCellBackgrounds() {
        guard PeekSettings.load()[.peekWallpaper] else {
            wallpaperPath = nil
            cells.forEach { $0.contents = nil }
            return
        }
        guard let loaded = wallpaper.current else { return }
        let key = loaded.key
        guard key != wallpaperPath,
              let source = loaded.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        wallpaperPath = key
        // One small aspect-filled copy of the enlarged wallpaper, shared by all cells.
        let scale = loaded.scale, pixels = screen.backingScaleFactor
        let size = CGSize(width: (cell.width * scale * pixels).rounded(), height: (cell.height * scale * pixels).rounded())
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.interpolationQuality = .high
        let fill = max(size.width / CGFloat(source.width), size.height / CGFloat(source.height))
        let w = CGFloat(source.width) * fill, h = CGFloat(source.height) * fill
        ctx.draw(source, in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        guard let small = ctx.makeImage() else { return }
        for (i, l) in cells.enumerated() {
            let f = grid.fraction(of: i), part = 1 / scale
            l.contents = small
            // Unit coordinates, bottom-left based.
            l.contentsRect = CGRect(x: f.x * (1 - part), y: (1 - f.y) * (1 - part), width: part, height: part)
            l.opacity = 0.42
        }
    }

    private func updateTracks(_ workspaces: [Workspace], display: CGSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for track in tracks.values { track.rail.isHidden = true }
        for ws in workspaces where ws.isScrolling && cells.indices.contains(ws.index) {
            guard let range = scrollingViewport(ws.windows, display: display) else { continue }
            let frame = cells[ws.index].frame
            let rail: CALayer, thumb: CALayer
            if let track = tracks[ws.index] {
                (rail, thumb) = track
            } else {
                rail = CALayer()
                thumb = CALayer()
                rail.zPosition = 10000
                rail.cornerRadius = 2.5
                rail.backgroundColor = NSColor.black.withAlphaComponent(0.48).cgColor
                thumb.cornerRadius = 1.5
                rail.addSublayer(thumb)
                root.addSublayer(rail)
                tracks[ws.index] = (rail, thumb)
            }
            rail.isHidden = false
            rail.frame = CGRect(x: frame.minX + 12, y: frame.minY + 4, width: frame.width - 24, height: 5)
            let width = rail.bounds.width - 2
            let fraction = range.upperBound - range.lowerBound
            let length = max(6, width * fraction)
            let offset = (width - length) * range.lowerBound / (1 - fraction)
            thumb.frame = CGRect(x: 1 + offset, y: 1, width: length, height: 3)
            thumb.backgroundColor = accent.cgColor
        }
    }

    func show(_ workspaces: [Workspace], updateHighlight: Bool, flash: Bool = true) {
        let display = screen.frame.size
        updateCellBackgrounds()
        updateTracks(workspaces, display: display)
        for (i, l) in cells.enumerated() {
            let active = workspaces.first { $0.index == i }?.isActive == true
            if active && updateHighlight && !dragging {
                slide(highlight, to: l.frame, animated: !highlight.isHidden)
                highlight.isHidden = false
            }
        }

        // Windows live on root (not inside their cell) so one can slide from cell to cell.
        var seen = Set<UInt32>()
        let ranks = WindowShots.stackingRanks()
        for ws in workspaces where ws.index < cells.count {
            let cellFrame = cells[ws.index].frame
            for win in ws.windows {
                let r = windowRect(tile: win.frame, captured: shots[win.windowID]?.size)
                // Rift reports top-left based frames; layers are bottom-left based.
                let clip = ws.isScrolling ? scrollingPreview(r, display: display) : nil
                if ws.isScrolling && clip == nil { continue }
                let visible = clip?.frame ?? r
                let rect = CGRect(x: cellFrame.minX + visible.minX / display.width * cell.width,
                                  y: cellFrame.minY + (1 - visible.maxY / display.height) * cell.height,
                                  width: visible.width / display.width * cell.width,
                                  height: visible.height / display.height * cell.height).insetBy(dx: 1, dy: 1)
                if ws.isScrolling && (rect.size.width < 1 || rect.size.height < 1) { continue }
                seen.insert(win.windowID)
                let container: CALayer
                let isNew: Bool
                if let existing = windowLayers[win.windowID] {
                    container = existing; isNew = false
                } else {
                    container = CALayer()
                    container.cornerRadius = 2
                    container.minificationFilter = .trilinear
                    container.masksToBounds = true
                    root.addSublayer(container)
                    windowLayers[win.windowID] = container
                    isNew = true
                }
                // Above the resting highlight. During a drag the outline crosses thumbnails.
                container.zPosition = 1 + (ranks[win.windowID] ?? 0)
                if let img = picture(of: win.windowID) {
                    container.contents = img
                    container.contentsGravity = .resize
                    container.backgroundColor = nil
                } else {
                    container.contents = nil
                    container.backgroundColor = (ws.isActive ? accent.withAlphaComponent(0.7) : ink.withAlphaComponent(0.35)).cgColor
                }
                // Change the source crop and its destination together. A spring
                // overshoot on a cropped column would cross the cell edge.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                container.contentsRect = clip?.contents ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                if ws.isScrolling { container.removeAllAnimations() }
                slide(container, to: rect, animated: !isNew && !ws.isScrolling)
                CATransaction.commit()
                if let rgb = win.hostColor, rect.width >= 7, rect.height >= 6 {
                    let mark = hostMarks[win.windowID] ?? CALayer()
                    if mark.superlayer == nil {
                        mark.zPosition = 2
                        mark.cornerRadius = 1.5
                        mark.borderWidth = 0.5
                        mark.borderColor = NSColor.black.withAlphaComponent(0.55).cgColor
                        container.addSublayer(mark)
                        hostMarks[win.windowID] = mark
                    }
                    mark.frame = CGRect(x: 1, y: rect.height - 4, width: min(11, rect.width - 2), height: 3)
                    mark.backgroundColor = NSColor(srgbRed: CGFloat(rgb >> 16 & 255)/255,
                        green: CGFloat(rgb >> 8 & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: 1).cgColor
                } else {
                    hostMarks.removeValue(forKey: win.windowID)?.removeFromSuperlayer()
                }
                if let icon = icon(for: win.bundleID) {
                    // In the corner, clear of the thumbnail's content.
                    let side = min(max(min(rect.width, rect.height) * 0.35, 8), 16)
                    var bottom: CGFloat = 1
                    if let rail = tracks[ws.index]?.rail, !rail.isHidden {
                        bottom = max(bottom, min(rect.height - side, rail.frame.maxY + 2 - rect.minY))
                    }
                    let frame = CGRect(x: rect.width - side - 1, y: bottom, width: side, height: side)
                    if let existing = iconLayers[win.windowID] {
                        // Same spring as the thumbnail, so the icon stays centered on the way.
                        slide(existing, to: frame, animated: !isNew)
                    } else {
                        let i = CALayer()
                        let scale = screen.backingScaleFactor
                        i.frame = frame
                        i.contentsScale = scale
                        i.contents = icon.layerContents(forContentsScale: scale)
                        i.contentsGravity = .resizeAspect
                        container.addSublayer(i)
                        iconLayers[win.windowID] = i
                    }
                }
            }
        }
        for (id, layer) in windowLayers where !seen.contains(id) {
            layer.removeFromSuperlayer()
            windowLayers[id] = nil
            iconLayers[id] = nil
            hostMarks[id] = nil
        }
        thumbnails = thumbnails.filter { seen.contains($0.key) }
        if flash { self.flash() }
    }

    private func picture(of id: UInt32) -> CGImage? {
        let shot = shots[id]
        if let thumbnail = thumbnails[id], thumbnail.takenAt > shot?.capturedAt ?? 0 { return thumbnail.image }
        return shot?.content
    }

    /// Workspaces left a while ago show what they looked like then: capture their windows
    /// again while the overview is up, and swap the pictures in as they arrive.
    private func refreshThumbnails() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - thumbnailsAskedAt >= 2 else { return }
        thumbnailsAskedAt = now
        // The active workspace is captured by every switch already.
        let ids = shots.workspaces.filter { !$0.isActive }.flatMap { $0.windows.map(\.windowID) }.filter { $0 != 0 }
        Task(priority: .utility) { @MainActor [weak self] in
            // Out of the way of the switch's own captures, and one at a time.
            try? await Task.sleep(nanoseconds: 100_000_000)
            var taken = 0
            for id in ids {
                let asked = ProcessInfo.processInfo.systemUptime
                guard let image = await WindowCapture.body(id, scale: 1, background: true), let self else { continue }
                taken += 1
                // A switch or an earlier batch may have taken a newer picture meanwhile.
                guard asked > (self.shots[id]?.capturedAt ?? 0), asked > (self.thumbnails[id]?.takenAt ?? 0) else { continue }
                self.thumbnails[id] = (image, asked)
                self.windowLayers[id]?.contents = image
                self.windowLayers[id]?.backgroundColor = nil
            }
            debugLog("peek thumbnails \(taken)/\(ids.count) in \(Int((ProcessInfo.processInfo.systemUptime - now) * 1000))ms")
        }
    }

    func drag(toColumn col: CGFloat, row: CGFloat) {
        if !dragging {
            dragging = true
            highlight.removeAnimation(forKey: "slide.position")
            flash()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.zPosition = 10001
        highlight.frame = cells[0].frame.offsetBy(dx: col * (cell.width + gap), dy: -row * (cell.height + gap))
        highlight.isHidden = false
        CATransaction.commit()
    }

    func releaseDrag(at index: Int) {
        dragging = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.zPosition = 0
        CATransaction.commit()
        preview(index: index)
        if !pinned && !PeekSettings.load()[.peek] { dismiss() }
    }

    /// Optimistic move: the target cell is known before Rift has finished switching.
    func preview(index: Int) {
        guard index >= 0, index < cells.count else { return }
        slide(highlight, to: cells[index].frame, animated: !highlight.isHidden)
        highlight.isHidden = false
        flash()
    }

    func togglePin() {
        pinned.toggle()
        fadeOut?.cancel()
        if pinned || dragging { flash() } else { dismiss() }
    }

    private func dismiss() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self, !self.pinned, self.window.alphaValue == 0 else { return }
            self.window.orderOut(nil)
        }
    }

    private func flash() {
        guard dragging || pinned || PeekSettings.load()[.peek] else { return }
        applyColors()
        refreshThumbnails()
        if !window.isVisible { rise() }
        window.orderFrontRegardless()
        window.invalidateShadow()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.08; window.animator().alphaValue = 1 }
        fadeOut?.cancel()
        guard !pinned && !dragging else { return }
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        fadeOut = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hold, execute: work)
    }

    /// Appearing: float up a few points while fading in.
    private func rise() {
        let rest = NSPoint(x: margin, y: margin)
        body.setFrameOrigin(NSPoint(x: rest.x, y: rest.y - 8))
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.16
            $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
            body.animator().setFrameOrigin(rest)
        } completionHandler: { [weak self] in self?.window.invalidateShadow() }
    }

    private func icon(for bundleID: String?) -> NSImage? {
        guard let id = bundleID else { return nil }
        if let cached = icons[id] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 24, height: 24)   // picks the matching representation
        icons[id] = img
        return img
    }

    /// Nudge toward `dir` and spring back: the grid has no more workspaces there.
    func bump(_ dir: String) {
        let settings = PeekSettings.load()
        let d = min(60, max(0, settings["edgeBumpPoints"] ?? 10))
        let (dx, dy): (CGFloat, CGFloat) = switch dir {
        case "left": (-d, 0)
        case "right": (d, 0)
        case "up": (0, d)       // layer y points up
        default: (0, -d)
        }
        let total = min(600, max(1, settings["edgeBumpMs"] ?? 220)) / 1000
        let peak = min(0.95, max(0.05, settings["edgePeak"] ?? 0.35))
        let rest = NSPoint(x: margin, y: margin)
        NSAnimationContext.runAnimationGroup {
            $0.duration = total * peak
            $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
            body.animator().setFrameOrigin(NSPoint(x: rest.x + dx, y: rest.y + dy))
        } completionHandler: { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup {
                $0.duration = total * (1 - peak)
                $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.body.animator().setFrameOrigin(rest)
            } completionHandler: { self.window.invalidateShadow() }
        }
    }
}

private extension NSColor {
    convenience init(_ color: RGB) { self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1) }
}
