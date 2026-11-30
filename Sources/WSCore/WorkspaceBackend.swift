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

    public init(index: Int, isActive: Bool, windows: [WindowInfo]) {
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

    public init(frame: CGRect, bundleID: String?, windowID: UInt32, isFocused: Bool = false) {
        self.frame = frame; self.bundleID = bundleID; self.windowID = windowID; self.isFocused = isFocused
    }
}
