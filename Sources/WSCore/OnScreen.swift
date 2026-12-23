import CoreGraphics

/// Rift parks a window by pushing it off screen, keeping a sliver of about a point.
public func isShowing(_ frame: CGRect, on screen: CGRect) -> Bool {
    let part = frame.intersection(screen)
    return part.width > 40 && part.height > 40
}

/// Whether the real windows have finished moving: arriving ones are on screen and
/// departing ones are gone. Rift answers a switch before that is true.
public func windowsInPlace(arriving: [CGRect], departing: [CGRect], screen: CGRect) -> Bool {
    arriving.allSatisfy { isShowing($0, on: screen) } && !departing.contains { isShowing($0, on: screen) }
}

/// Windows of `workspace` that belong on `screen`: a scrolling workspace leaves
/// scrolled-off columns parked at the edges, so captures and handoff must not wait for them.
public func onScreenWindows(in workspace: Workspace, on screen: CGRect, excluding carried: UInt32? = nil) -> [UInt32] {
    workspace.windows.compactMap { window in
        guard window.windowID != 0, window.windowID != carried else { return nil }
        if workspace.isScrolling, !isShowing(window.frame, on: screen) { return nil }
        return window.windowID
    }
}
