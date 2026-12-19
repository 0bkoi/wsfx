import AppKit
import SwiftUI

/// How the window's background looks.
public struct Glass: Equatable {
    public var tint: Color
    /// 0...1, of the tint only.
    public var opacity: Double
    /// Radius in points; 0 leaves what is behind sharp.
    public var blur: Int
    /// Whether the tint is light, so text and controls are drawn dark.
    public var isLight: Bool

    public init(tint: Color = Color(red: 0x18 / 255, green: 0x21 / 255, blue: 0x33 / 255), opacity: Double = 0.55, blur: Int = 12,
                isLight: Bool = false) {
        self.tint = tint
        self.opacity = opacity
        self.blur = blur
        self.isLight = isLight
    }
}

/// What the floating window is showing; changing it resizes or repaints the window.
public final class FloatState: ObservableObject {
    @Published public var collapsed: Bool { didSet { changed() } }
    /// Size while not collapsed. The height is fixed: content that is taller scrolls.
    @Published public var width: CGFloat { didSet { changed() } }
    private let height: CGFloat
    @Published public var glass = Glass() { didSet { changed() } }
    var changed: () -> Void = {}

    public init(width: CGFloat, height: CGFloat, collapsed: Bool = false) {
        self.width = width
        self.height = height
        self.collapsed = collapsed
    }

    var size: CGSize { collapsed ? CGSize(width: 56, height: 56) : CGSize(width: width, height: height) }
    var radius: CGFloat { collapsed ? 28 : 16 }
}

/// A borderless, translucent window that stays above tiled windows without becoming the
/// active app. It follows `state`; `FloatingShell` draws the usual contents.
public final class FloatingController {
    /// A borderless panel refuses keyboard focus unless told otherwise.
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { true }

        // The panel is almost never the key window, which would leave every control grey.
        // AppKit asks these to decide how to draw them; answering yes colours them without
        // taking the keyboard from the app in use. Private: if they go, controls are grey again.
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
    }

    /// Controls react to the first click even though the app is never frontmost.
    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private let state: FloatState
    private let window: Window

    public init<Content: View>(state: FloatState, rootView: Content) {
        self.state = state
        window = Window(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        // Above tiled windows, and above the slide overlay so it stays put while switching.
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.isOpaque = false
        window.backgroundColor = .clear
        // No system shadow: it is cast by whatever is opaque enough inside, shows through the
        // glass, and stays as it was after the contents change.
        window.hasShadow = false
        let host = Host(rootView: rootView)
        host.sizingOptions = []
        window.contentView = host
        let visible = NSScreen.main?.visibleFrame ?? .zero
        window.setFrame(CGRect(x: visible.maxX - 16, y: visible.maxY - 16, width: 0, height: 0), display: false)
        // didSet fires before SwiftUI redraws; resize on the next turn of the run loop.
        state.changed = { [weak self] in DispatchQueue.main.async { self?.fit() } }
        fit()
        window.orderFrontRegardless()
        BackgroundBlur.set(state.glass.blur, on: window)
    }

    /// Resizes around the top corner nearer to the screen edge and stays on screen.
    private func fit() {
        // Text and controls are drawn to suit the glass, not the system's light or dark mode.
        let appearance: NSAppearance.Name = state.glass.isLight ? .aqua : .darkAqua
        if window.appearance?.name != appearance { window.appearance = NSAppearance(named: appearance) }
        let old = window.frame, size = state.size
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? old
        var x = old.midX > visible.midX ? old.maxX - size.width : old.minX
        var y = old.maxY - size.height
        x = min(max(x, visible.minX), visible.maxX - size.width)
        y = min(max(y, visible.minY), visible.maxY - size.height)
        let new = CGRect(x: x, y: y, width: size.width, height: size.height)
        if new != old { window.setFrame(new, display: true) }
        BackgroundBlur.set(state.glass.blur, on: window)
    }
}
