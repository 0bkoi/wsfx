import AppKit
import WSCore

/// The wallpaper, everywhere it moves: the desktop window, and the copy the window slide
/// draws inside its own panel. Both are placed here from one camera, so they cannot part.
/// The overview draws still pictures from `current`. With the wsfx wallpaper off, or none
/// chosen, there is no desktop window and the image is a capture of the macOS wallpaper.
final class Wallpaper {
    struct Loaded {
        let key: String
        let scale: CGFloat
        let image: NSImage
    }

    private(set) var current: Loaded?
    /// The window slide's copy, screen sized; it only has to be put in the slide's panel.
    let slideCopy = CALayer()
    /// A slide has let go: ask Rift where we are.
    var onSlideEnd: (() -> Void)?
    /// Take this before asking Rift, and hand it back to `move` with the answer.
    var ticket: Int { camera.ticket }
    private let screen: NSScreen
    private let grid: Grid
    private var desktop: DesktopPresentation?
    private var camera = WallpaperCamera()
    private var placement: WallpaperPlacement
    private var slideCopyKey: String?
    private var path: String?                       // of the image on the desktop window
    private var systemCapture = Date.distantPast
    private var captures = 0

    init(screen: NSScreen, grid: Grid) {
        self.screen = screen
        self.grid = grid
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: 1)
        slideCopy.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        reload()
        prepareSlide()
    }

    /// Takes up the switches, image and zoom from the settings. Cheap when nothing changed.
    /// An image that cannot be read leaves the previous one.
    func reload() {
        let settings = PeekSettings.load()
        placement.moves = settings[.parallax]
        let scale = CGFloat(settings[.wallpaperZoom] / 100)
        guard settings[.wallpaper], let wanted = settings.wallpaperPath else { return useSystem() }
        let key = "\(wanted) \(scale)"
        if current?.key == key {
            rest()
            return
        }
        guard let image = path == wanted ? current?.image : NSImage(contentsOfFile: wanted) else {
            debugLog("wallpaper unreadable: \(wanted)")
            if desktop == nil { useSystem() }
            return
        }
        path = wanted
        current = Loaded(key: key, scale: scale, image: image)
        use(scale: scale)
        if let desktop {
            desktop.show(image, placement: placement)
            rest()
        } else {
            desktop = DesktopPresentation(screen: screen, image: image, placement: placement,
                                          at: placement.position(of: camera.index))
        }
    }

    private func use(scale: CGFloat) {
        let moves = placement.moves
        placement = WallpaperPlacement(grid: grid, screenSize: screen.frame.size, scale: scale)
        placement.moves = moves
    }

    /// Puts the desktop where it belongs, for changed settings. A slide is left to finish.
    private func rest() {
        if !camera.isSliding { desktop?.place(at: placement.position(of: camera.index)) }
    }

    /// The macOS wallpaper can change at any time without telling anyone, so it is captured
    /// again when a switch comes half a minute or more after the last capture.
    private func useSystem() {
        if desktop != nil {
            desktop?.close()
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
            self.current = Loaded(key: "system \(self.captures)", scale: 1, image: NSImage(cgImage: image, size: size))
            self.use(scale: 1)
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
        if animated { desktop?.spring(to: target) } else { desktop?.place(at: target) }
    }

    /// Brings the slide's copy up to date. False if there is no image to draw yet.
    @discardableResult
    func prepareSlide() -> Bool {
        guard let current else { return false }
        placement.moves = PeekSettings.load()[.parallax]
        if current.key != slideCopyKey {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            placement.configure(slideCopy, image: current.image, backingScale: screen.backingScaleFactor)
            CATransaction.commit()
            slideCopyKey = current.key
        }
        return true
    }

    /// Starts or turns a slide towards workspace `index`, the camera passing `cells`
    /// (column and row, fractional) at even times. Call inside the transaction that
    /// animates the windows: everything then starts on the same frame.
    func slide(to index: Int, through cells: [CGPoint], duration: Double) {
        let points = cells.map { placement.position(column: $0.x, row: $0.y) }
        guard let target = points.last else { return }
        let joining = !camera.isSliding
        camera.slide(to: index)
        slideCopy.position = target
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = points.map { NSValue(point: $0) }
        animation.duration = duration
        slideCopy.add(animation, forKey: "parallax")
        desktop?.travel(points, duration: duration, joining: joining)
    }

    /// Both copies go where the fingers have the camera; a `slide` or `endSlide` follows.
    func drag(to cell: CGPoint, from index: Int) {
        if !camera.isSliding { camera.slide(to: index) }
        let position = placement.position(column: cell.x, row: cell.y)
        slideCopy.removeAnimation(forKey: "parallax")
        slideCopy.position = position
        desktop?.track(position)
    }

    func endSlide() {
        slideCopy.removeAllAnimations()
        if camera.endSlide() { onSlideEnd?() }
    }
}
