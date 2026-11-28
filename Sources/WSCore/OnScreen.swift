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
