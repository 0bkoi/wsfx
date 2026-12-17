import CoreGraphics
import Foundation
import WSCore

/// Window pictures, straight from WindowServer (see `WindowServer.capture`).
enum WindowCapture {
    /// WindowServer answers one capture at a time; more in flight only makes each wait
    /// longer. Two keep it busy. Overview thumbnails queue behind a switch's captures.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "wsfx window capture"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// A capture of window `id` that is not blank, or nil.
    private static func picture(_ id: UInt32, sharp: Bool, priority: Operation.QueuePriority = .normal) async -> CGImage? {
        await withCheckedContinuation { done in
            let operation = BlockOperation {
                let image = WindowServer.capture(id, sharp: sharp)
                done.resume(returning: image.flatMap { isBlank($0) ? nil : ready($0) })
            }
            operation.queuePriority = priority
            queue.addOperation(operation)
        }
    }

    /// A plain bitmap copy: Core Animation would otherwise copy the capture itself, on the
    /// main thread during commit, which stalls a switch for hundreds of milliseconds.
    private static func ready(_ image: CGImage) -> CGImage {
        displayReady(image)
    }

    /// JankyBorders is a bare executable: its windows carry no application name.
    private static var bordersProcesses: [pid_t: Bool] = [:]
    private static let bordersLock = NSLock()
    private static func isBorders(_ pid: pid_t) -> Bool {
        bordersLock.lock()
        defer { bordersLock.unlock() }
        if let known = bordersProcesses[pid] { return known }
        var name = [CChar](repeating: 0, count: 64)
        let found = proc_name(pid, &name, UInt32(name.count)) > 0 && String(cString: name) == "borders"
        bordersProcesses[pid] = found
        return found
    }

    static func capture(_ ids: Set<UInt32>, scale requested: CGFloat) async -> [UInt32: WindowShot] {
        let capturedAt = ProcessInfo.processInfo.systemUptime
        let onScreen = await MainActor.run { WindowServer.onScreenWindows() }
        let around = borderWindows(of: Array(ids), among: onScreen)
        return await withTaskGroup(of: (UInt32, WindowShot?).self) { group in
            // Bound a startup pass across all workspaces so it cannot enqueue
            // every screenshot in front of a switch or handoff capture.
            var pending = ids.dropFirst(2).makeIterator()
            for id in ids.prefix(2) {
                group.addTask { (id, await capture(id, border: around[id], scale: requested, capturedAt: capturedAt)) }
            }
            var shots: [UInt32: WindowShot] = [:]
            for await (id, shot) in group {
                shots[id] = shot
                if let next = pending.next() {
                    group.addTask { (next, await capture(next, border: around[next], scale: requested, capturedAt: capturedAt)) }
                }
            }
            return shots
        }
    }

    /// The border window of each of `ids` that has one, among the windows `onScreen`,
    /// and its reach beyond the window.
    private static func borderWindows(of ids: [UInt32], among onScreen: [UInt32]) -> [UInt32: (window: UInt32, outset: CGFloat)] {
        let borders: [(id: UInt32, frame: CGRect)] = onScreen.compactMap { id in
            guard let pid = WindowServer.owner(id), isBorders(pid), let frame = WindowServer.bounds(id) else { return nil }
            return (id, frame)
        }
        guard !borders.isEmpty else { return [:] }
        var found: [UInt32: (window: UInt32, outset: CGFloat)] = [:]
        for id in ids {
            guard let match = WindowServer.bounds(id).flatMap({ borderWindow(around: $0, among: borders) }) else { continue }
            found[id] = (match.id, match.outset)
        }
        return found
    }

    private static func capture(_ id: UInt32, border: (window: UInt32, outset: CGFloat)?,
                                scale requested: CGFloat, capturedAt: TimeInterval) async -> WindowShot? {
        guard let bounds = WindowServer.bounds(id), bounds.width >= 1, bounds.height >= 1 else { return nil }
        let sharp = requested > 1
        let started = ProcessInfo.processInfo.systemUptime
        let elapsed = { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }
        async let ring: (image: CGImage?, took: Int) = {
            guard let border else { return (nil, 0) }
            return (await picture(border.window, sharp: sharp), elapsed())
        }()
        let content = await picture(id, sharp: sharp)
        let own = elapsed()
        let (image, around) = await ring
        if max(own, around) > 500 {
            debugLog("slow capture id=\(id) window=\(own)ms border=\(around)ms")
        }
        guard let content else { return nil }
        var shot = WindowShot(content: content, scale: sharp ? CGFloat(content.width) / bounds.width : 1,
                              capturedAt: capturedAt)
        if let image, let border { shot.border = (image, border.outset) }
        return shot
    }

    /// The window body alone, at the size it has now: for a window just resized, and for
    /// the overview's thumbnails (`background`: after anything a switch asked for).
    static func body(_ id: UInt32, scale: CGFloat, background: Bool = false) async -> CGImage? {
        await picture(id, sharp: scale > 1, priority: background ? .low : .normal)
    }
}
