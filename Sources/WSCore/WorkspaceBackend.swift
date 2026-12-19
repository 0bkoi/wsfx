import CoreGraphics

/// What the effects need from a window manager. Rift is the only implementation so far;
/// yabai / AeroSpace would add a file next to RiftBackend.swift.
public protocol WorkspaceBackend {
    /// Calls back (on the main queue) whenever the active workspace may have changed.
    func subscribe(onChange: @escaping () -> Void)
    /// Index of the active workspace in the grid, 0-based.
    func activeIndex() -> Int?
    func workspaces() -> [Workspace]
    /// Switches to `index`, taking `window` along if given. Blocks until the window
    /// manager answers or gives up, so call it off the main queue.
    func switchWorkspace(to index: Int, carrying window: UInt32?) -> Bool
}

public struct Workspace {
    public let index: Int
    public let isActive: Bool
    public let windows: [WindowInfo]

    public let isScrolling: Bool

    public init(index: Int, isActive: Bool, windows: [WindowInfo], isScrolling: Bool = false) {
        self.isScrolling = isScrolling
        self.index = index; self.isActive = isActive; self.windows = windows
    }

    /// The window a "move to workspace" takes along.
    public var focusedWindow: UInt32? { windows.first { $0.isFocused && $0.windowID != 0 }?.windowID }
}

public struct WindowInfo {
    public let frame: CGRect
    public let bundleID: String?
    public let windowID: UInt32
    public let isFocused: Bool
    public let hostColor: UInt32?
    public let column: Int?

    public init(frame: CGRect, bundleID: String?, windowID: UInt32, isFocused: Bool = false,
                column: Int? = nil, title: String = "") {
        self.hostColor = bundleID == "net.kovidgoyal.kitty" ? TerminalHost.color(title) : nil
        self.column = column
        self.frame = frame; self.bundleID = bundleID; self.windowID = windowID; self.isFocused = isFocused
    }
}
