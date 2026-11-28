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

    static func iconsAndSlivers(in area: CGRect, displayID: CGDirectDisplayID, scale: CGFloat) async -> CGImage? {
        let windows = onScreenWindows()
        let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
        let desktopLevel = CGWindowLevelForKey(.desktopIconWindow)
        let center = CGPoint(x: area.midX, y: area.midY)
        var iconID: CGWindowID?
        var sliverIDs: Set<CGWindowID> = []
        for info in windows {
            guard let id = windowID(info),
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  let layer = info[kCGWindowLayer as String] as? Int32 else { continue }
            if iconID == nil, let finderPID, info[kCGWindowOwnerPID as String] as? pid_t == finderPID,
               layer == desktopLevel, frame.contains(center) {
                iconID = id
            }
            // Shadows of parked windows can reach inward beyond Rift's outer layout gap.
            let tolerance: CGFloat = info[kCGWindowOwnerName as String] as? String == "borders" ? 16 : 1
            let atRight = abs(frame.minX - area.maxX) <= tolerance && frame.maxX > area.maxX
            let atLeft = abs(frame.maxX - area.minX) <= tolerance && frame.minX < area.minX
            if layer == 0 && (atRight || atLeft) { sliverIDs.insert(id) }
        }
        guard iconID != nil || !sliverIDs.isEmpty else { return nil }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = display(for: area, id: displayID, in: content) else { return nil }
            let slivers = content.windows.filter { sliverIDs.contains($0.windowID) }
            let sliverImage: CGImage?
            if slivers.isEmpty {
                sliverImage = nil
            } else {
                let filter = SCContentFilter(display: display, including: slivers)
                sliverImage = await screenshot(filter, in: localRect(area, on: display), scale: scale, resolution: .best)
            }
            guard let iconWindow = content.windows.first(where: { $0.windowID == iconID }) else { return sliverImage }
            // A display inclusion filter can silently omit Finder's desktop-level icon window.
            let filter = SCContentFilter(desktopIndependentWindow: iconWindow)
            let iconRect = CGRect(origin: .zero, size: iconWindow.frame.size)
            guard let icons = await screenshot(filter, in: iconRect, scale: scale, resolution: .best, ignoreWindowShadow: true)
            else { return sliverImage }

            let output = pixelSize(area.size, scale: scale)
            let colorSpace = icons.colorSpace ?? CGColorSpaceCreateDeviceRGB()
            guard let context = CGContext(data: nil, width: Int(output.width), height: Int(output.height),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return sliverImage }
            let frame = iconWindow.frame
            let destination = CGRect(x: (frame.minX - area.minX) * scale, y: (area.maxY - frame.maxY) * scale,
                                     width: frame.width * scale, height: frame.height * scale)
            context.draw(icons, in: destination)
            if let sliverImage { context.draw(sliverImage, in: CGRect(origin: .zero, size: output)) }
            return context.makeImage()
        } catch {
            debugLog("desktop icon inventory failed: \(error.localizedDescription)")
            return nil
        }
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
