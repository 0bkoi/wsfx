import CoreGraphics

/// Off-screen windows whose cached capture is not the size of their tile, or missing:
/// moving a window away re-tiles the ones it leaves behind, and nothing else captures
/// them there. `stubborn` holds the tile sizes a fresh capture already failed to match
/// (a window that keeps its own size), so those are not asked for again and again.
public func staleOffScreen(_ workspaces: [Workspace], captured: [UInt32: CGSize],
                           stubborn: [UInt32: CGSize]) -> [WindowInfo] {
    workspaces.filter { !$0.isActive }.flatMap(\.windows).filter { window in
        window.windowID != 0 && !sameSize(captured[window.windowID], window.frame.size)
            && !sameSize(stubborn[window.windowID], window.frame.size)
    }
}

public func sameSize(_ a: CGSize?, _ b: CGSize) -> Bool {
    guard let a else { return false }
    return abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
}
