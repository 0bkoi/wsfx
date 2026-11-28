import CoreGraphics

/// What the effects need from a window manager. Rift is the only implementation so far;
/// yabai / AeroSpace would add a file next to RiftBackend.swift.
public protocol WorkspaceBackend {
    /// Calls back (on the main queue) whenever the active workspace may have changed.
    func subscribe(onChange: @escaping () -> Void)
    /// Index of the active workspace in the grid, 0-based.
    func activeIndex() -> Int?
    func workspaces() -> [Workspace]
}

public struct Workspace {
    public let index: Int
    public let isActive: Bool
    public let windows: [WindowInfo]
}

public struct WindowInfo {
    public let frame: CGRect
    public let bundleID: String?
    public let windowID: UInt32
}
