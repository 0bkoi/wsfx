import AppKit
import WSCore

/// One window's last captured image: the body alone, without the shadow WindowServer
/// draws around it (`WindowShadow` stands in for that).
struct WindowShot {
    let content: CGImage
    /// Pixels per point: 1, or the backing scale for sharp captures.
    let scale: CGFloat
    /// Request time lets the cache reject captures that complete out of order.
    let capturedAt: TimeInterval
    /// What JankyBorders draws around the window, and how far it reaches beyond the body.
    var border: (image: CGImage, outset: CGFloat)?
    /// The window body in points. Rift reports the tile it assigned, which a window
    /// that keeps its own size or aspect ratio does not fill.
    var size: CGSize { CGSize(width: CGFloat(content.width) / scale, height: CGFloat(content.height) / scale) }
}

/// Window captures shared by the Peek overview and the workspace slide.
///
/// Captures follow each window, including windows Rift parks off screen whose last
/// buffer is still available.
final class WindowShots {
    /// Main thread only.
    private(set) var shots: [UInt32: WindowShot] = [:]
    /// The latest Rift answer, used to lay out workspaces that are not on screen.
    private(set) var workspaces: [Workspace] = []
    /// The window that had the focus when each workspace was last active: it gets it back,
    /// and with it the larger shadow.
    private(set) var focused: [Int: UInt32] = [:]
    /// Called on the main thread with the IDs whose images changed.
    var onUpdate: [([UInt32]) -> Void] = []

    subscript(id: UInt32) -> WindowShot? { shots[id] }

    /// Windows a running slide draws sharp: a 1x capture must not replace theirs meanwhile.
    var sharp: Set<UInt32> = []


    /// Every known window by ID, with the frame Rift lays it out at and its workspace.
    func layout() -> [UInt32: (frame: CGRect, workspace: Int)] {
        var out: [UInt32: (CGRect, Int)] = [:]
        for ws in workspaces { for w in ws.windows where w.windowID != 0 { out[w.windowID] = (w.frame, ws.index) } }
        return out
    }

    /// Larger is nearer the front. Windows Rift has parked are still listed, in order.
    /// Main thread only.
    static func stackingRanks() -> [UInt32: CGFloat] {
        let frontToBack = MainActor.assumeIsolated { WindowServer.onScreenWindows() }
        return Dictionary(frontToBack.enumerated().map { ($1, CGFloat(frontToBack.count - $0)) }) { a, _ in a }
    }

    func setWorkspaces(_ list: [Workspace]) {
        workspaces = list
        let alive = Set(list.flatMap { $0.windows.map(\.windowID) })
        shots = shots.filter { alive.contains($0.key) }
        for ws in list where ws.isActive { focused[ws.index] = ws.focusedWindow }
        focused = focused.filter { alive.contains($0.value) }
    }

    /// Whether `id` shows the shadow of a focused window on workspace `index`.
    func isFocused(_ id: UInt32, on index: Int) -> Bool { focused[index] == id }

    func store(_ new: [UInt32: WindowShot]) {
        let kept = new.filter { id, shot in
            (shots[id]?.capturedAt ?? 0) <= shot.capturedAt &&
            acceptsCapture(newScale: shot.scale, oldScale: shots[id].map { Double($0.scale) }, keepSharp: sharp.contains(id))
        }
        guard !kept.isEmpty else { return }
        shots.merge(kept) { _, new in new }
        for f in onUpdate { f(Array(kept.keys)) }
    }

    static func capture(_ ids: [UInt32], scale: CGFloat = 1) async -> [UInt32: WindowShot] {
        let unique = Set(ids.filter { $0 != 0 })
        guard !unique.isEmpty else { return [:] }
        return await WindowCapture.capture(unique, scale: scale)
    }

    /// Delivers asynchronously on the main thread. Callers decide whether the
    /// switch or refresh that requested the capture is still current.
    static func capture(_ ids: [UInt32], scale: CGFloat = 1,
                        done: @escaping ([UInt32: WindowShot]) -> Void) {
        Task(priority: .userInitiated) {
            let new = await capture(ids, scale: scale)
            DispatchQueue.main.async { done(new) }
        }
    }

    func refresh(_ ids: [UInt32], scale: CGFloat = 1, accept: @escaping () -> Bool = { true },
                 done: (([UInt32: WindowShot]) -> Void)? = nil) {
        Self.capture(ids, scale: scale) { new in
            guard accept() else { return }
            self.store(new)
            done?(new)
        }
    }

    static func windowBounds(_ id: UInt32) -> CGRect? { WindowServer.bounds(id) }
}
