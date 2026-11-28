import CoreGraphics

/// Where a window's capture is drawn: at Rift's position, with the size the window
/// really has. Rift reports the tile it assigned, which a window that keeps its own
/// size or aspect ratio does not fill. Without a capture the tile is all we know.
public func windowRect(tile: CGRect, captured: CGSize?) -> CGRect {
    CGRect(origin: tile.origin, size: captured ?? tile.size)
}
