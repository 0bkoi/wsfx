import AppKit
import WSCore

// usage: wsfx-wallpaper <image> [--scale 1.12]
var opts: [String: String] = [:]
var positional: [String] = []
var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() {
    if a.hasPrefix("--") { opts[String(a.dropFirst(2))] = it.next() } else { positional.append(a) }
}
guard let path = positional.first, let image = NSImage(contentsOfFile: (path as NSString).expandingTildeInPath) else {
    FileHandle.standardError.write(Data("usage: wsfx-wallpaper <image> [--scale 1.12]\n".utf8))
    exit(2)
}

let grid = PeekSettings.load().grid
let scale = CGFloat(Double(opts["scale"] ?? "") ?? 1.12)

WallpaperInfo.publish(path: (path as NSString).expandingTildeInPath, scale: Double(scale))

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

guard let screen = NSScreen.main else { exit(1) }
let presentation = DesktopPresentation(screen: screen, image: image, grid: grid, scale: scale)
presentation.observeWindowSlides()
let backend: WorkspaceBackend = RiftBackend()

func sync(animated: Bool) {
    DispatchQueue.global().async {
        guard let index = backend.activeIndex() else { return }
        DispatchQueue.main.async { presentation.move(to: index, animated: animated) }
    }
}

backend.subscribe { sync(animated: true) }
// The target is announced before Rift has switched; Rift's own event then only confirms it.
// With the window slide on, the slide starts the wallpaper itself so both leave from the same spot.
let gotoObserver = GotoObserver(count: grid.cols * grid.rows) {
    if !PeekSettings.load().windowSlideEnabled { presentation.move(to: $0, animated: true) }
}
sync(animated: false)
app.run()
