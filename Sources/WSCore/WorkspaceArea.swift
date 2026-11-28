import AppKit

/// visibleFrame reserves the Dock and menu bar. SketchyBar can extend below
/// that inset, even when its windows are behind normal application windows.
public func workspaceArea(on screen: NSScreen) -> CGRect {
    var area = screen.visibleFrame
    guard let primary = NSScreen.screens.first,
          let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] else { return area }
    let top = primary.frame.maxY - screen.frame.maxY
    for w in windows where (w[kCGWindowOwnerName as String] as? String)?.lowercased() == "sketchybar" {
        guard let bounds = w[kCGWindowBounds as String] as? [String: Any],
              let bar = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              bar.minY <= top + 1, bar.maxY > top, bar.maxX > area.minX, bar.minX < area.maxX else { continue }
        area.size.height = max(0, min(area.maxY, primary.frame.maxY - bar.maxY) - area.minY)
    }
    return area
}
