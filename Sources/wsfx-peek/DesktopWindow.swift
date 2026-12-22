import AppKit

/// A borderless window above the system wallpaper and below desktop icons.
final class DesktopWindow {
    private let window: NSWindow
    /// Some of it can be seen, or none.
    var onVisibilityChange: ((Bool) -> Void)?
    private var occlusion: NSObjectProtocol?

    init(screen: NSScreen, content: CALayer) {
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                          backing: .buffered, defer: false, screen: screen)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.addSublayer(content)
        window.contentView = view
        occlusion = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.onVisibilityChange?(self.window.occlusionState.contains(.visible))
        }
        window.orderFrontRegardless()
    }

    func close() {
        occlusion.map(NotificationCenter.default.removeObserver)
        window.orderOut(nil)
    }
}
