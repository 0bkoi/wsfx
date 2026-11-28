import AppKit
import ScreenCaptureKit
import WSCore

/// The wallpaper: the desktop window with its parallax, and the image the slide and the
/// overview draw their own copies from. With the wsfx wallpaper off, or none chosen, there
/// is no window and that image is a capture of the macOS wallpaper.
final class Wallpaper {
    struct Loaded {
        let key: String
        let scale: CGFloat
        let image: NSImage
    }

    private(set) var current: Loaded?
    private let screen: NSScreen
    private let grid: Grid
    private var desktop: DesktopPresentation?
    private var index = 0
    private var path: String?                       // of the image on the desktop window
    private var systemCapture = Date.distantPast
    private var captures = 0

    init(screen: NSScreen, grid: Grid) {
        self.screen = screen
        self.grid = grid
        reload()
    }

    /// Takes up the switches, image and zoom from the settings. Cheap when nothing changed.
    /// An image that cannot be read leaves the previous one.
    func reload() {
        let settings = PeekSettings.load()
        let scale = CGFloat(settings[.wallpaperZoom] / 100)
        guard settings[.wallpaper], let wanted = settings.wallpaperPath else { return useSystem() }
        let key = "\(wanted) \(scale)"
        if current?.key == key {
            desktop?.rest(at: index)
            return
        }
        guard let image = path == wanted ? current?.image : NSImage(contentsOfFile: wanted) else {
            debugLog("wallpaper unreadable: \(wanted)")
            if desktop == nil { useSystem() }
            return
        }
        path = wanted
        current = Loaded(key: key, scale: scale, image: image)
        if let desktop {
            desktop.show(image, scale: scale)
            desktop.rest(at: index)
        } else {
            desktop = DesktopPresentation(screen: screen, image: image, grid: grid, scale: scale)
            desktop?.move(to: index, animated: false)
        }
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
        }
    }

    /// The Dock draws the wallpaper of each display in a window of its own.
    private static func captureSystem(scale: CGFloat) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let window = content.windows.first(where: {
                  $0.owningApplication?.bundleIdentifier == "com.apple.dock"
                      && $0.title?.hasPrefix("Wallpaper-") == true && $0.frame.origin == .zero
              }) else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return image.map { displayReady($0) }
    }

    func move(to index: Int, animated: Bool) {
        self.index = index
        desktop?.move(to: index, animated: animated)
    }

    /// Travels with the window slide: the desktop stays visible in the margin around it.
    func follow(_ path: [CGPoint], duration: Double) {
        desktop?.follow(path, duration: duration)
    }
}
