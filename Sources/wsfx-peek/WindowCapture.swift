import CoreGraphics
import Foundation
import ScreenCaptureKit
import WSCore

enum WindowCapture {
    private static let catalog = Catalog()

    /// JankyBorders is a bare executable: its windows carry no application name.
    private static func isBorders(_ pid: pid_t) -> Bool {
        var name = [CChar](repeating: 0, count: 64)
        return proc_name(pid, &name, UInt32(name.count)) > 0 && String(cString: name) == "borders"
    }

    /// SCWindow references can be reused across position changes. Refresh the index
    /// when new window IDs appear so known windows need no lookup before the switch.
    private actor Catalog {
        private var windows: [UInt32: SCWindow] = [:]
        /// JankyBorders' windows among them, as of the last query.
        private(set) var borders: [SCWindow] = []
        private var pending: Task<[UInt32: SCWindow]?, Never>?
        private var lastQuery = -Double.infinity

        func matching(_ ids: Set<UInt32>) async -> [SCWindow] {
            if let pending {
                // Known windows need not wait for a lookup triggered by another batch.
                if ids.allSatisfy({ windows[$0] != nil }) {
                    return ids.compactMap { windows[$0] }
                }
                let result = await pending.value
                return ids.compactMap { (result ?? windows)[$0] }
            }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastQuery >= 0.25,
                  ids.contains(where: { windows[$0] == nil }) || now - lastQuery >= 5 else {
                return ids.compactMap { windows[$0] }
            }
            lastQuery = now
            let query = Task { () -> [UInt32: SCWindow]? in
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                    return Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
                } catch {
                    debugLog("window capture enumeration failed: \(error.localizedDescription)")
                    return nil
                }
            }
            pending = query
            let known = ids.compactMap { windows[$0] }
            if known.count == ids.count {
                Task { await update(from: query) }
                return known
            }
            await update(from: query)
            return ids.compactMap { windows[$0] }
        }

        private func update(from query: Task<[UInt32: SCWindow]?, Never>) async {
            if let result = await query.value {
                windows = result
                borders = result.values.filter { $0.owningApplication.map { isBorders($0.processID) } ?? false }
            }
            pending = nil
        }
    }

    static func capture(_ ids: Set<UInt32>, scale requested: CGFloat) async -> [UInt32: WindowShot] {
        let capturedAt = ProcessInfo.processInfo.systemUptime
        let windows = await catalog.matching(ids)
        let around = await borderWindows(of: windows.map(\.windowID))
        return await withTaskGroup(of: (UInt32, WindowShot?).self) { group in
            // Bound a startup pass across all workspaces so it cannot enqueue
            // every screenshot in front of a switch or handoff capture.
            var pending = windows.dropFirst(4).makeIterator()
            for window in windows.prefix(4) {
                group.addTask { (window.windowID, await capture(window, border: around[window.windowID], scale: requested, capturedAt: capturedAt)) }
            }
            var shots: [UInt32: WindowShot] = [:]
            for await (id, shot) in group {
                shots[id] = shot
                if let window = pending.next() {
                    group.addTask { (window.windowID, await capture(window, border: around[window.windowID], scale: requested, capturedAt: capturedAt)) }
                }
            }
            return shots
        }
    }

    /// The border window of each of `ids` that has one, and its reach beyond the window.
    ///
    /// Not through `CGWindowList`: off the main thread it stalls the slide (see `WindowServer`).
    private static func borderWindows(of ids: [UInt32]) async -> [UInt32: (window: SCWindow, outset: CGFloat)] {
        let candidates = await catalog.borders
        let byID = Dictionary(candidates.map { ($0.windowID, $0) }) { a, _ in a }
        let borders: [(id: UInt32, frame: CGRect)] = byID.keys.compactMap { id in
            WindowServer.bounds(id).map { (id, $0) }
        }
        var found: [UInt32: (window: SCWindow, outset: CGFloat)] = [:]
        for id in ids {
            guard let match = WindowServer.bounds(id).flatMap({ borderWindow(around: $0, among: borders) }),
                  let window = byID[match.id] else { continue }
            found[id] = (window, match.outset)
        }
        return found
    }

    /// A border alone: nothing but the ring, whether or not its window is on screen.
    private static func picture(ofBorder window: SCWindow, size: CGSize, scale: CGFloat) async -> CGImage? {
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.captureResolution = scale > 1 ? .best : .nominal
        config.ignoreGlobalClipSingleWindow = true
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        config.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return (try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)).map { displayReady($0) }
    }

    private static func capture(_ window: SCWindow, border: (window: SCWindow, outset: CGFloat)?,
                                scale requested: CGFloat, capturedAt: TimeInterval) async -> WindowShot? {
        guard let size = WindowShots.windowBounds(window.windowID)?.size else { return nil }
        let started = ProcessInfo.processInfo.systemUptime
        let elapsed = { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }
        async let ring: (image: CGImage?, took: Int) = {
            guard let border else { return (nil, 0) }
            let around = CGSize(width: size.width + 2 * border.outset, height: size.height + 2 * border.outset)
            let image = await picture(ofBorder: border.window, size: around, scale: max(1, requested))
            return (image, elapsed())
        }()
        let taken = await capture(window, scale: requested, capturedAt: capturedAt)
        let own = elapsed()
        let (image, around) = await ring
        if max(own, around) > 500 {
            debugLog("slow capture id=\(window.windowID) \(window.owningApplication?.applicationName ?? "?") window=\(own)ms border=\(around)ms")
        }
        guard var shot = taken else { return nil }
        if let image, let border { shot.border = (image, border.outset) }
        return shot
    }

    /// The window body alone, at the size it has now. Used for a window just resized,
    /// where the shadowed capture above would have to guess where the body is.
    static func body(_ id: UInt32, size: CGSize, scale: CGFloat) async -> CGImage? {
        guard let window = await catalog.matching([id]).first else { return nil }
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.scalesToFit = true
        config.preservesAspectRatio = false
        config.captureResolution = scale > 1 ? .best : .nominal
        config.ignoreGlobalClipSingleWindow = true
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        else { return nil }
        let ready = displayReady(image)
        return isBlank(ready) ? nil : ready
    }

    private static func capture(_ window: SCWindow, scale requested: CGFloat,
                                capturedAt: TimeInterval) async -> WindowShot? {
        guard let bounds = WindowShots.windowBounds(window.windowID), bounds.width >= 1, bounds.height >= 1 else {
            return nil
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = requested > 1 ? max(1, CGFloat(filter.pointPixelScale)) : 1
        let width = Int((bounds.width * scale).rounded())
        let height = Int((bounds.height * scale).rounded())
        let config = SCStreamConfiguration()
        // ScreenCaptureKit fits the entire shadowed surface into the requested output
        // and leaves unused pixels to the right and bottom. Reserve room for the shadow
        // so the body is sampled at the requested pixel density.
        let shadowSpace = Int(160 * scale)
        config.width = width + shadowSpace
        config.height = height + shadowSpace
        config.scalesToFit = false
        config.captureResolution = requested > 1 ? .best : .nominal
        config.ignoreGlobalClipSingleWindow = true
        config.ignoreShadowsSingleWindow = false
        config.showsCursor = false
        do {
            let image = displayReady(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
            if let body = capturedWindowBody(in: image, width: width, height: height, shadowSpace: shadowSpace),
               let content = image.cropping(to: body), !isBlank(content) {
                return WindowShot(image: image, content: content, left: body.minX / scale, top: body.minY / scale,
                                  right: (CGFloat(image.width) - body.maxX) / scale,
                                  bottom: (CGFloat(image.height) - body.maxY) / scale,
                                  scale: scale, capturedAt: capturedAt)
            }
            guard !isBlank(image) else {
                debugLog("blank capture dropped id=\(window.windowID)")
                return nil
            }
            config.width = width
            config.height = height
            config.ignoreShadowsSingleWindow = true
            let content = displayReady(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
            guard content.width == width, content.height == height, !isBlank(content) else {
                debugLog("blank or invalid capture dropped id=\(window.windowID)")
                return nil
            }
            return WindowShot(image: content, content: content, left: 0, top: 0, right: 0, bottom: 0,
                              scale: scale, capturedAt: capturedAt)
        } catch {
            debugLog("window capture failed id=\(window.windowID): \(error.localizedDescription)")
            return nil
        }
    }
}
