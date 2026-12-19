import CoreGraphics

/// Where a window's capture is drawn: at Rift's position, with the size the window
/// really has. Rift reports the tile it assigned, which a window that keeps its own
/// size or aspect ratio does not fill. Without a capture the tile is all we know.
public func windowRect(tile: CGRect, captured: CGSize?) -> CGRect {
    CGRect(origin: tile.origin, size: captured ?? tile.size)
}

/// Ignore Rift's 1pt parking sliver. CALayer source coordinates start at bottom left.
public func scrollingPreview(_ frame: CGRect, display: CGSize) -> (frame: CGRect, contents: CGRect)? {
    let part = frame.intersection(CGRect(origin: .zero, size: display))
    guard part.width > 1, part.height > 1 else { return nil }
    return (part, CGRect(x: (part.minX - frame.minX) / frame.width,
                         y: (frame.maxY - part.maxY) / frame.height,
                         width: part.width / frame.width, height: part.height / frame.height))
}

/// Parked columns share an edge coordinate, so their union loses the strip's
/// length. Count each column once, weighted by its width, excluding gaps.
public func scrollingViewport(_ windows: [WindowInfo], display: CGSize) -> ClosedRange<CGFloat>? {
    var columns: [Int: CGRect] = [:]
    for window in windows {
        guard let index = window.column, window.frame.width > 1 else { continue }
        if window.frame.width > (columns[index]?.width ?? 0) { columns[index] = window.frame }
    }
    var total: CGFloat = 0
    var start: CGFloat?
    var end: CGFloat = 0
    for (_, frame) in columns.sorted(by: { $0.key < $1.key }) {
        if let part = scrollingPreview(frame, display: display)?.frame {
            if start == nil { start = total + part.minX - frame.minX }
            end = total + part.maxX - frame.minX
        }
        total += frame.width
    }
    guard let start, end > start, total - (end - start) > 1 else { return nil }
    return max(0, start / total)...min(1, end / total)
}
