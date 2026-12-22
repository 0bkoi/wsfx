import AppKit
import WSCore

/// The wallpaper: which picture, and where the camera has it. It is drawn once, on a
/// canvas that the desktop window and the window slide's panel both show. The overview
/// draws still pictures from `current`. With the wsfx wallpaper off, or none chosen, there
/// is no desktop window and the picture is a capture of the macOS wallpaper. A video plays
/// on the canvas, and `current` has its first frame.
final class Wallpaper {
    struct Loaded {
        let key: String
        let scale: CGFloat
        let image: NSImage
    }

    private(set) var current: Loaded?
    /// A slide has let go: ask Rift where we are.
    var onSlideEnd: (() -> Void)?
    /// Take this before asking Rift, and hand it back to `move` with the answer.
    var ticket: Int { camera.ticket }
    private let screen: NSScreen
    private let grid: Grid
    /// Nil only if macOS no longer has what `SharedLayer` needs; there is no wallpaper then,
    /// and no slide.
    private let canvas: WallpaperCanvas?
    private var desktop: DesktopWindow?
    private let monitor = PlaybackMonitor()
    private var camera = WallpaperCamera()
    private var placement: WallpaperPlacement
    private var path: String?                       // of the image on the desktop window
    private var systemCapture = Date.distantPast
    private var captures = 0

    init(screen: NSScreen, grid: Grid) {
        self.screen = screen
        self.grid = grid
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: 1)
        canvas = WallpaperCanvas(size: screen.frame.size, backingScale: screen.backingScaleFactor)
        if canvas == nil { debugLog("no wallpaper: this macOS cannot share a layer between windows") }
        monitor.onChange = { [weak self] in self?.play($0) }
        play(monitor.state)
        reload()
    }

    private func play(_ state: WallpaperPlayback) {
        guard let canvas, canvas.plays != state.plays else { return }
        canvas.plays = state.plays
        if canvas.hasMotion { debugLog("wallpaper motion \(state.plays ? "plays" : "paused")") }
    }

    /// The picture at `path`, the first frame if it is a video. Nil if it cannot be read.
    static func still(_ path: String) -> NSImage? {
        WallpaperPlayback.isVideo(path) ? WallpaperVideo.firstFrame(of: path) : NSImage(contentsOfFile: path)
    }

    /// Shows the wallpaper as the screen has it, wherever the layer is put.
    func makeView() -> CALayer? { canvas?.makeView() }

    /// Takes up the switches, image and zoom from the settings. Cheap when nothing changed.
    /// An image that cannot be read leaves the previous one.
    func reload() {
        guard let canvas else { return }
        let settings = PeekSettings.load()
        placement.moves = settings[.parallax]
        monitor.state.pausesOnBattery = settings[.pauseOnBattery]
        let scale = CGFloat(settings[.wallpaperZoom] / 100)
        guard settings[.wallpaper], let wanted = settings.wallpaperPath else { return useSystem() }
        let key = "\(wanted) \(scale)"
        if current?.key == key {
            showParticles(settings)
            rest()
            return
        }
        guard let image = path == wanted ? current?.image : Wallpaper.still(wanted) else {
            debugLog("wallpaper unreadable: \(wanted)")
            if desktop == nil { useSystem() }
            return
        }
        path = wanted
        current = Loaded(key: key, scale: scale, image: image)
        use(scale: scale)
        canvas.show(image, video: WallpaperPlayback.isVideo(wanted) ? wanted : nil, placement: placement)
        showParticles(settings)
        rest()
        if desktop == nil {
            desktop = DesktopWindow(screen: screen, content: canvas.makeView())
            desktop?.onVisibilityChange = { [weak self] in self?.monitor.state.isVisible = $0 }
        }
    }

    private func showParticles(_ settings: PeekSettings) {
        canvas?.show(ParticleStyle(rawValue: settings[.particles]) ?? .off,
                     amount: settings[.particleAmount] / 100, rate: settings[.particleRate], placement: placement)
    }

    private func use(scale: CGFloat) {
        let moves = placement.moves
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: scale)
        placement.moves = moves
    }

    /// Puts the picture where it belongs, for changed settings. A slide is left to finish.
    private func rest() {
        if !camera.isSliding { canvas?.place(at: placement.position(of: camera.index)) }
    }

    /// The macOS wallpaper can change at any time without telling anyone, so it is captured
    /// again when a switch comes half a minute or more after the last capture.
    private func useSystem() {
        if desktop != nil {
            desktop?.close()
            // The panel alone would show them, for the length of a switch.
            canvas?.show(.off, amount: 0, rate: 1, placement: placement)
            monitor.state.isVisible = true
            desktop = nil
            path = nil
            current = nil
            systemCapture = .distantPast
        }
        guard Date().timeIntervalSince(systemCapture) > 30 else { return }
        systemCapture = Date()
        let pixels = screen.backingScaleFactor
        let size = screen.frame.size
        Task { @MainActor [weak self] in
            let image = await Wallpaper.captureSystem(scale: pixels)
            guard let self, self.desktop == nil else { return }
            guard let image else {
                debugLog("system wallpaper capture failed")
                self.systemCapture = .distantPast
                return
            }
            self.captures += 1
            let picture = NSImage(cgImage: image, size: size)
            self.current = Loaded(key: "system \(self.captures)", scale: 1, image: picture)
            self.use(scale: 1)
            self.canvas?.show(picture, placement: self.placement)
            self.rest()
        }
    }

    /// The Dock draws the wallpaper of each display in a window of its own.
    private static func captureSystem(scale: CGFloat) async -> CGImage? {
        // A window list off the main thread stalls it (see `WindowServer`).
        let windows = await MainActor.run { CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [] }
        guard let id = windows.first(where: { info in
            let bounds = (info[kCGWindowBounds as String] as? [String: Any]).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            return info[kCGWindowOwnerName as String] as? String == "Dock"
                && (info[kCGWindowName as String] as? String)?.hasPrefix("Wallpaper-") == true && bounds?.origin == .zero
        })?[kCGWindowNumber as String] as? CGWindowID,
              let image = WindowServer.capture(id, sharp: scale > 1) else { return nil }
        return displayReady(image)
    }

    /// To where Rift, or a notice of where it is going, says we are.
    func move(to index: Int, ticket: Int, animated: Bool) {
        guard camera.report(index, ticket: ticket) else { return }
        placement.moves = PeekSettings.load()[.parallax]
        let target = placement.position(of: index)
        if animated { canvas?.spring(to: target) } else { canvas?.place(at: target) }
    }

    /// Takes up the parallax setting. False if there is no picture to draw yet.
    func prepareSlide() -> Bool {
        guard current != nil else { return false }
        placement.moves = PeekSettings.load()[.parallax]
        return true
    }

    /// Starts or turns a slide towards workspace `index`, the camera passing `cells`
    /// (column and row, fractional) at even times. Call inside the transaction that
    /// animates the windows: everything then starts on the same frame.
    func slide(to index: Int, through cells: [CGPoint], duration: Double) {
        let points = cells.map { placement.position(column: $0.x, row: $0.y) }
        let joining = !camera.isSliding
        camera.slide(to: index)
        canvas?.travel(points, duration: duration, joining: joining)
    }

    /// The picture goes where the fingers have the camera; a `slide` or `endSlide` follows.
    func drag(to cell: CGPoint, from index: Int) {
        if !camera.isSliding { camera.slide(to: index) }
        canvas?.track(placement.position(column: cell.x, row: cell.y))
    }

    func endSlide() {
        if camera.endSlide() { onSlideEnd?() }
    }
}
