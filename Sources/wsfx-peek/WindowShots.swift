import AppKit
import WSCore

/// One window's last captured image, shadow included, as WindowServer composites it.
struct WindowShot {
    let image: CGImage
    /// The window body without its shadow; shares the pixels of `image`.
    let content: CGImage
    /// Shadow margins around the window body, in points.
    let left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat
    /// Pixels per point: 1, or the backing scale for sharp captures.
    let scale: CGFloat
    /// Request time lets the cache reject captures that complete out of order.
    let capturedAt: TimeInterval
    /// What JankyBorders draws around the window, and how far it reaches beyond the body.
    var border: (image: CGImage, outset: CGFloat)?
    /// `image` is an earlier capture, kept for the shadow around the body: draw `content`
    /// over it.
    var borrowed = false
    /// The window body in points. Rift reports the tile it assigned, which a window
    /// that keeps its own size or aspect ratio does not fill.
    var size: CGSize { CGSize(width: CGFloat(content.width) / scale, height: CGFloat(content.height) / scale) }
}

/// Window captures shared by the Peek overview and the workspace slide.
///
/// The capture filter follows each window, including windows Rift parks off screen
/// whose last buffer is still available. Peek only shows the
/// body; the slide draws the full image so shadows match the real windows.
final class WindowShots {
    /// Main thread only.
    private(set) var shots: [UInt32: WindowShot] = [:]
    /// The latest Rift answer, used to lay out workspaces that are not on screen.
    private(set) var workspaces: [Workspace] = []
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
    static func stackingRanks() -> [UInt32: CGFloat] {
        let frontToBack = WindowServer.onScreenWindows()
        return Dictionary(frontToBack.enumerated().map { ($1, CGFloat(frontToBack.count - $0)) }) { a, _ in a }
    }

    func setWorkspaces(_ list: [Workspace]) {
        workspaces = list
        let alive = Set(list.flatMap { $0.windows.map(\.windowID) })
        shots = shots.filter { alive.contains($0.key) }
    }

    func store(_ new: [UInt32: WindowShot]) {
        let kept = new.filter { id, shot in
            (shots[id]?.capturedAt ?? 0) <= shot.capturedAt &&
            acceptsCapture(newScale: shot.scale, oldScale: shots[id].map { Double($0.scale) }, keepSharp: sharp.contains(id))
        }
        guard !kept.isEmpty else { return }
        shots.merge(kept, uniquingKeysWith: keepingSurroundings)
        for f in onUpdate { f(Array(kept.keys)) }
    }

    /// A window that is parked or has lost the focus is captured with less shadow, or none,
    /// and a plainer border. Take its new contents but keep what surrounded it before. Only
    /// for an opaque window: the earlier contents are still under there.
    private func keepingSurroundings(_ old: WindowShot, _ new: WindowShot) -> WindowShot {
        guard shrinksShadow(from: old.left, old.size, to: new.left, new.size), isOpaque(new.content) else { return new }
        return WindowShot(image: old.image, content: new.content, left: old.left, top: old.top,
                          right: old.right, bottom: old.bottom, scale: new.scale, capturedAt: new.capturedAt,
                          border: old.border, borrowed: true)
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
