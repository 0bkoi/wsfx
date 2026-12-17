import WSCore
import AppKit
import WSCore
import ScreenCaptureKit

enum DesktopCapture {
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func imageBelow(
        _ panelID: CGWindowID, in area: CGRect, displayID: CGDirectDisplayID
    ) async -> CGImage? {
        // WindowServer lists on-screen windows from front to back.
        let ids = onScreenWindows().compactMap(windowID)
        guard let panelIndex = ids.firstIndex(of: panelID) else { return nil }
        let excludedIDs = Set(ids[...panelIndex])
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = display(for: area, id: displayID, in: content) else { return nil }
            let excluded = content.windows.filter { excludedIDs.contains($0.windowID) }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)
            return await screenshot(filter, in: localRect(area, on: display), scale: 1, resolution: .nominal)
        } catch {
            debugLog("desktop capture inventory failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Finder's desktop icons and the edges of parked windows Rift leaves showing, as
    /// they would look over the wallpaper in `area`. Each window is captured on its own
    /// and drawn where it is, parked windows over their shadow, back to front.
    static func iconsAndSlivers(in area: CGRect, displayID: CGDirectDisplayID, scale: CGFloat) async -> CGImage? {
        // A window list off the main thread stalls it (see `WindowServer`).
        let windows = await MainActor.run { onScreenWindows() }
        let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
        let desktopLevel = CGWindowLevelForKey(.desktopIconWindow)
        let center = CGPoint(x: area.midX, y: area.midY)
        var icons: (id: CGWindowID, frame: CGRect)?
        var slivers: [(id: CGWindowID, frame: CGRect, isBorder: Bool)] = []
        for info in windows {
            guard let id = windowID(info),
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  let layer = info[kCGWindowLayer as String] as? Int32 else { continue }
            if icons == nil, let finderPID, info[kCGWindowOwnerPID as String] as? pid_t == finderPID,
               layer == desktopLevel, frame.contains(center) {
                icons = (id, frame)
            }
            // Shadows of parked windows can reach inward beyond Rift's outer layout gap.
            let isBorder = info[kCGWindowOwnerName as String] as? String == "borders"
            let tolerance: CGFloat = isBorder ? 16 : 1
            let atRight = abs(frame.minX - area.maxX) <= tolerance && frame.maxX > area.maxX
            let atLeft = abs(frame.maxX - area.minX) <= tolerance && frame.minX < area.minX
            if layer == 0 && (atRight || atLeft) { slivers.append((id, frame, isBorder)) }
        }
        guard icons != nil || !slivers.isEmpty else { return nil }

        let output = pixelSize(area.size, scale: scale)
        let space = CGDisplayCopyColorSpace(displayID)
        guard output.width > 0, output.height > 0,
              let context = CGContext(data: nil, width: Int(output.width), height: Int(output.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        /// Where a window at `frame` (top-left based) lands, in the context's pixels.
        func place(_ frame: CGRect) -> CGRect {
            CGRect(x: (frame.minX - area.minX) * scale, y: (area.maxY - frame.maxY) * scale,
                   width: frame.width * scale, height: frame.height * scale)
        }
        var drew = false
        if let icons, let image = WindowServer.capture(icons.id, sharp: scale > 1) {
            context.draw(image, in: place(icons.frame))
            drew = true
        }
        // The list runs front to back.
        for sliver in slivers.reversed() {
            guard let image = WindowServer.capture(sliver.id, sharp: scale > 1) else { continue }
            let target = place(sliver.frame)
            if !sliver.isBorder { WindowShadow.unfocused?.draw(in: context, around: target, pixelsPerPoint: scale) }
            context.draw(image, in: target)
            drew = true
        }
        return drew ? context.makeImage() : nil
    }

    private static func onScreenWindows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] ?? []
    }

    private static func windowID(_ info: [String: Any]) -> CGWindowID? {
        info[kCGWindowNumber as String] as? CGWindowID
    }

    private static func display(for area: CGRect, id: CGDirectDisplayID, in content: SCShareableContent) -> SCDisplay? {
        guard !area.isEmpty else { return nil }
        return content.displays.first { $0.displayID == id && $0.frame.contains(area) }
    }

    private static func localRect(_ area: CGRect, on display: SCDisplay) -> CGRect {
        area.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    }

    private static func pixelSize(_ size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    private static func screenshot(
        _ filter: SCContentFilter, in rect: CGRect, scale: CGFloat, resolution: SCCaptureResolutionType,
        ignoreWindowShadow: Bool = false
    ) async -> CGImage? {
        let output = pixelSize(rect.size, scale: scale)
        guard output.width > 0, output.height > 0 else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = Int(output.width)
        configuration.height = Int(output.height)
        configuration.captureResolution = resolution
        configuration.showsCursor = false
        configuration.shouldBeOpaque = false
        configuration.ignoreShadowsSingleWindow = ignoreWindowShadow
        do {
            return displayReady(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration))
        } catch {
            debugLog("desktop screenshot failed: \(error.localizedDescription)")
            return nil
        }
    }
}
