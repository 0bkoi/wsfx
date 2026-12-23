import AppKit
import notify
import WSCore

/// Turns key presses into switches. It is the only place that decides where to go:
/// it asks Rift where we are, moves the animation, and sends Rift one switch at a time.
/// Everything here runs on the main queue.
final class Dispatcher {
    private enum Phase {
        case idle
        /// Waiting for Rift to say which workspace is active.
        case querying
        /// The animation is being prepared; Rift has not been asked yet.
        case arming(id: UUID, earliest: Double, accepted: Double, ready: Bool)
        case sending
    }

    private struct Press {
        /// Ties the log lines of one press together.
        let number: Int
        let target: SwitchTarget
        /// Take the focused window along.
        let move: Bool
        /// The workspace a drag started from; it no longer applies anywhere else.
        var origin: Int? = nil
    }

    private let grid: Grid
    private let backend: WorkspaceBackend
    private let transition: DesktopTransition
    private let bump: (Direction) -> Void
    /// Told which workspace is active whenever the switches under way are done.
    private let settled: (Int) -> Void
    private var phase = Phase.idle
    private var presses = 0
    /// The press whose target Rift will be sent next.
    private var latest = 0
    private var queue = SwitchQueue(active: 0)
    private var workspaces: [Workspace] = []
    /// Presses that arrived while the query was out.
    private var held: [Press] = []
    /// Whether the switches under way take a window along, and which one.
    private var moving = false
    private var carried: UInt32?
    /// Switching and moving cannot share the one queued destination: presses of the other
    /// kind wait until the switches under way are done.
    private var deferred: [Press] = []

    /// A switch is under way, so Rift's change events are our own and may be intermediate.
    var busy: Bool { if case .idle = phase { return false } else { return true } }

    init(grid: Grid, backend: WorkspaceBackend, transition: DesktopTransition, bump: @escaping (Direction) -> Void,
         settled: @escaping (Int) -> Void) {
        self.grid = grid
        self.backend = backend
        self.transition = transition
        self.bump = bump
        self.settled = settled
        _ = DistributedNotificationCenter.default().addObserver(
            forName: .init(SwitchRequest.press), object: nil, queue: .main) { [weak self] note in
            guard let self, let token = note.object as? String, let info = note.userInfo,
                  let target = (info["direction"] as? String).flatMap(Direction.init).map(SwitchTarget.step)
                    ?? (info["workspace"] as? Int).map(SwitchTarget.workspace),
                  let expires = info["expires"] as? Double, ProcessInfo.processInfo.systemUptime < expires else { return }
            DistributedNotificationCenter.default().postNotificationName(
                .init(SwitchRequest.accepted), object: token, userInfo: nil, deliverImmediately: true)
            self.presses += 1
            self.accept(Press(number: self.presses, target: target, move: info["move"] as? Bool ?? false),
                        waited: info["waited"] as? Int ?? 0)
        }
    }

    /// Query Rift again before committing. A numeric shortcut during the drag
    /// invalidates its origin, so we never jump from a stale workspace.
    func releaseDrag(from: Int, to: Int) {
        guard !busy, from != to else { return }
        presses += 1
        enqueue(Press(number: presses, target: .workspace(to), move: false, origin: from))
    }

    /// A stroke that switches to the neighbour, like a key press.
    func swipe(_ direction: Direction) {
        presses += 1
        accept(Press(number: presses, target: .step(direction), move: false), waited: 0)
    }

    private func accept(_ press: Press, waited: Int) {
        debugLog("press #\(press.number) \(press.move ? "move " : "")\(press.target) waited \(waited)ms")
        enqueue(press)
    }

    private func enqueue(_ press: Press) {
        switch phase {
        case .idle:
            // Others can switch behind our back: ask rather than remember.
            phase = .querying
            held = [press]
            DispatchQueue.global(qos: .userInteractive).async { [backend] in
                let found = backend.workspaces()
                DispatchQueue.main.async { self.start(found) }
            }
        case .querying:
            held.append(press)
        case .arming, .sending:
            if deferred.isEmpty && press.move == moving { step(press) }
            else { deferred.append(press) }
        }
    }

    private func start(_ found: [Workspace]) {
        guard let active = found.first(where: \.isActive)?.index else {
            debugLog("press dropped: Rift did not answer")
            phase = .idle
            held = []
            return
        }
        workspaces = found
        queue = SwitchQueue(active: active)
        let waiting = held
        held = []
        phase = .idle
        guard let first = waiting.first else { return }
        moving = first.move
        carried = moving ? found.first(where: \.isActive)?.focusedWindow : nil
        let same = waiting.prefix { $0.move == moving }
        deferred = Array(waiting.dropFirst(same.count))
        if moving && carried == nil { debugLog("move dropped: no focused window") }
        else { same.forEach(step) }
        // Nothing to send, e.g. every press was at the edge.
        if case .idle = phase { resume() }
    }

    private func resume() {
        let waiting = deferred
        deferred = []
        waiting.forEach(enqueue)
    }

    /// Moves the target by one press and points the animation at it.
    private func step(_ press: Press) {
        let move: (from: Int, to: Int)
        switch press.target {
        case .step(let direction):
            guard let next = queue.press(direction, grid: grid, count: workspaces.count) else {
                debugLog("edge #\(press.number)")
                bump(direction)
                return
            }
            move = next
        case .workspace(let index):
            guard press.origin == nil || press.origin == queue.head else {
                debugLog("drag dropped #\(press.number): began at \(press.origin ?? -1), now at \(queue.head)")
                return
            }
            guard workspaces.contains(where: { $0.index == index }), let next = queue.jump(to: index) else { return }
            move = next
        }
        latest = press.number
        notify_post(GotoObserver.prefix + "\(move.to)")
        let settings = PeekSettings.load()
        let now = ProcessInfo.processInfo.systemUptime
        var arm: UUID?
        var deadline: Double?
        if case .idle = phase {
            // Give the picture a head start over the real windows.
            // With no picture to show first there is nothing to wait for.
            let lead = settings[.slide] ? settings[.switchLead] : 0
            let id = UUID()
            phase = .arming(id: id, earliest: now + lead / 1000, accepted: now, ready: false)
            arm = id
            deadline = max(now + lead / 1000, now + 0.16)
            DispatchQueue.main.asyncAfter(deadline: .now() + (deadline! - now)) { self.send(arm: id) }
        } else if case .arming(let id, _, let accepted, _) = phase {
            arm = id
            deadline = max(now, accepted + 0.16)
        }
        transition.prepare(grid.direction(from: move.from, to: move.to), from: move.from, to: move.to,
                           source: windows(move.from), target: windows(move.to), carried: carried,
                           deadline: deadline) { [weak self] in
            if let arm { self?.ready(arm) }
        }
    }

    /// The window taken along is drawn on its own, not as part of either workspace.
    private func windows(_ index: Int) -> [UInt32] {
        guard let workspace = workspaces.first(where: { $0.index == index }) else { return [] }
        guard let screen = NSScreen.screens.first else {
            return workspace.windows.map(\.windowID).filter { $0 != 0 && $0 != carried }
        }
        return onScreenWindows(in: workspace, on: CGRect(origin: .zero, size: screen.frame.size), excluding: carried)
    }

    private func ready(_ id: UUID) {
        guard case .arming(id, let earliest, let accepted, false) = phase else { return }
        phase = .arming(id: id, earliest: earliest, accepted: accepted, ready: true)
        let wait = earliest - ProcessInfo.processInfo.systemUptime
        if wait <= 0 { send(arm: id) }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.send(arm: id) } }
    }

    /// The head start is over (animation ready, or its deadline passed).
    private func send(arm id: UUID) {
        guard case .arming(id, _, let accepted, let ready) = phase else { return }
        send(since: accepted, note: ready ? "ready" : "NOT ready")
    }

    private func send(since: Double, note: String) {
        guard let target = queue.take() else {
            finish(success: true)
            return
        }
        phase = .sending
        let number = latest
        let asked = ProcessInfo.processInfo.systemUptime
        let done: (Bool) -> Void = { success in
            let ms = { (from: Double, to: Double) in Int((to - from) * 1000) }
            debugLog("rift -> \(target) for #\(number) \(note) after \(ms(since, asked))ms, took \(ms(asked, ProcessInfo.processInfo.systemUptime))ms"
                     + (success ? "" : " FAILED"))
            self.queue.finish(success: success)
            if success && self.queue.wanted != nil {
                self.send(since: ProcessInfo.processInfo.systemUptime, note: "queued")
            } else {
                self.finish(success: success)
            }
        }
        let window = carried
        DispatchQueue.global(qos: .userInteractive).async { [backend] in
            let success = backend.switchWorkspace(to: target, carrying: window)
            DispatchQueue.main.async { done(success) }
        }
    }

    private func finish(success: Bool) {
        phase = .idle
        settled(queue.active)
        transition.settled(success: success)
        if success { resume() } else { deferred = [] }
    }
}
