import AppKit
import QuartzCore
import WSCore

// The resident program: the wallpaper and its parallax, the workspace slide, and a brief
// overview of the grid on every switch, like OverviewPeek.qml on Hyprland.
// usage: wsfx-peek [--hold 0.8]
//        wsfx-peek --set-wallpaper <file>    write it to the settings and exit
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--set-wallpaper" {
    let path = URL(fileURLWithPath: CommandLine.arguments[2]).path
    guard Wallpaper.still(path) != nil else {
        FileHandle.standardError.write(Data("not an image or video: \(path)\n".utf8))
        exit(1)
    }
    guard (try? PeekSettings.save(["wallpaperImage": path, "wallpaperEnabled": 1])) == true else {
        FileHandle.standardError.write(Data("could not write \(PeekSettings.url.path)\n".utf8))
        exit(1)
    }
    exit(0)
}
// Two residents would both act on every key press.
guard SwitchRequest.claimResident() else {
    FileHandle.standardError.write(Data("wsfx-peek is already running\n".utf8))
    exit(1)
}
var opts: [String: String] = [:]
var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() { if a.hasPrefix("--") { opts[String(a.dropFirst(2))] = it.next() } }
let grid = PeekSettings.load().grid
let hold = Double(opts["hold"] ?? "") ?? 0.8

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
guard let screen = NSScreen.main else { exit(1) }

let shots = WindowShots()
let wallpaper = Wallpaper(screen: screen, grid: grid)
let peek = PeekWindow(screen: screen, grid: grid, hold: hold, shots: shots, wallpaper: wallpaper)
let backend = RiftBackend()

if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }

// Window captures live in `shots`, shared with the workspace slide. The active workspace is
// captured on every trigger and again shortly after (windows coming back on screen may not
// have redrawn yet); the slide captures a workspace once more as it is left.
// Cells are laid out from Rift's current window list, so a moved window follows its new workspace.
// `all` (first launch) captures every workspace, windows hidden by Rift included.
let refreshQueue = DispatchQueue(label: "wsfx.refresh")
var generation = 0                                          // main thread only

func debugLog(_ line: String) { FlightLog.write(line) }

// Rift queries and window captures can finish after a newer key press.
var previewRevision = 0
var pendingIndex: Int?
/// Where Rift is, known as soon as a switch is done; the captures in `shots` follow later.
/// The revision turns away answers to questions asked before that.
var activeIndex: Int?
var activeRevision = 0
var reconciliation: DispatchWorkItem?
var queuedRefresh: DispatchWorkItem?

var followUps: [DispatchWorkItem] = []
var stubbornSizes: [UInt32: CGSize] = [:]                   // main thread only
var retileCheck: DispatchWorkItem?

// Asked a little after a change: Rift re-tiles after it announces one, and a window
// still being resized takes a second or more to capture. Kept apart from `refresh`
// so that such a capture never holds up the overview.
func captureRetiled() {
    retileCheck?.cancel()
    let item = DispatchWorkItem {
        DispatchQueue.global(qos: .utility).async {
            let ws = backend.workspaces()
            DispatchQueue.main.async {
                guard !ws.isEmpty else { return }
                let windows = ws.flatMap(\.windows)
                let captured = Dictionary(windows.compactMap { w in shots[w.windowID].map { (w.windowID, $0.size) } }) { a, _ in a }
                let stale = staleOffScreen(ws, captured: captured, stubborn: stubbornSizes)
                guard !stale.isEmpty else { return }
                shots.setWorkspaces(ws)
                // Sharp enough for a slide that starts from the cache.
                let scale = PeekSettings.load()[.startFromOldCapture] ? NSScreen.main?.backingScaleFactor ?? 1 : 1
                shots.refresh(stale.map(\.windowID), scale: scale, done: { new in
                    for window in stale {
                        guard let shot = new[window.windowID] else { continue }
                        stubbornSizes[window.windowID] = sameSize(shot.size, window.frame.size) ? nil : window.frame.size
                    }
                    debugLog("captured stale off-screen windows \(new.count)/\(stale.count) "
                             + new.map { "\($0.key)=\(Int($0.value.size.width))x\(Int($0.value.size.height))" }.joined(separator: ","))
                    peek.show(shots.workspaces, updateHighlight: false, flash: false)
                })
            }
        }
    }
    retileCheck = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
}

func refresh(all: Bool = false, followUp: Bool = true, flash: Bool = true) {
    captureRetiled()
    generation += 1
    let revision = previewRevision
    let mine = generation
    let t0 = Date()
    queuedRefresh?.cancel()
    // A slide may start from these long after, so they have to be sharp enough to show.
    let scale = !all && PeekSettings.load()[.startFromOldCapture] ? NSScreen.main?.backingScaleFactor ?? 1 : 1
    let work = DispatchWorkItem {
        let ws = backend.workspaces()
        let tQuery = Date().timeIntervalSince(t0)
        // Rift always has workspaces, so none means the query failed (timeout, not running):
        // keep what is cached rather than dropping every picture.
        guard !ws.isEmpty else { debugLog("gen \(mine) query failed, keeping the cache"); return }
        let ids = ws.filter { all || $0.isActive }.flatMap { $0.windows.map(\.windowID) }
        WindowShots.capture(ids, scale: scale) { new in
            let missed = ids.filter { new[$0] == nil }
            let tDone = Date().timeIntervalSince(t0)
            // A newer trigger is already queued: skip this stale result.
            let stale = mine != generation
            debugLog(String(format: "gen %d all=%@ query=%.0fms total=%.0fms windows=%d captured=%d missed=%@ stale=%@",
                            mine, "\(all)", tQuery * 1000, tDone * 1000, ws.flatMap(\.windows).count, new.count,
                            "\(missed)", "\(stale)"))
            guard !stale else { return }
            shots.setWorkspaces(ws)
            shots.store(new)
            let active = ws.first(where: { $0.isActive })?.index
            let acceptHighlight = revision == previewRevision && (pendingIndex == nil || pendingIndex == active)
            if acceptHighlight, active != nil {
                pendingIndex = nil
                reconciliation?.cancel()
            }
            peek.show(ws, updateHighlight: acceptHighlight, flash: flash && !all && acceptHighlight)
            guard followUp, let current = ws.first(where: { $0.isActive }) else { return }
            // Recapture the arrived workspace once its windows have redrawn.
            followUps.forEach { $0.cancel() }
            followUps = [0.25, 1.0].map { delay in
                let item = DispatchWorkItem {
                    guard mine == generation else { return }
                    shots.refresh(current.windows.map(\.windowID), scale: scale, accept: { mine == generation }) { _ in
                        peek.show(shots.workspaces, updateHighlight: false, flash: false)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return item
            }
        }
    }
    queuedRefresh = all ? nil : work
    refreshQueue.async(execute: work)
}

let desktopTransition = DesktopTransition(shots: shots, grid: grid, wallpaper: wallpaper)
let dispatcher = Dispatcher(grid: grid, backend: backend, transition: desktopTransition) { direction in
    peek.bump(direction.rawValue)
    refresh()
} settled: { index in
    activeRevision += 1
    activeIndex = index
}
func followActive(animated: Bool, then check: ((Int) -> Void)? = nil) {
    let ticket = wallpaper.ticket
    let revision = activeRevision
    DispatchQueue.global(qos: .userInitiated).async {
        guard let active = backend.activeIndex() else { return }
        DispatchQueue.main.async {
            if revision == activeRevision {
                activeIndex = active
                // Rift also announces the switch before this drag: only a real move ends it.
                if let origin = dragOrigin, origin != active {
                    desktopTransition.dropDrag()
                    cancelGridDrag()
                }
            }
            wallpaper.move(to: active, ticket: ticket, animated: animated)
            check?(active)
        }
    }
}

wallpaper.onSlideEnd = { followActive(animated: true) }

backend.subscribe {
    // While the dispatcher is switching it reports the end itself; an event then may be for
    // a workspace the presses have already left behind.
    var check: ((Int) -> Void)?
    if !dispatcher.busy {
        desktopTransition.release()
        check = desktopTransition.slideTargetCheck()
    }
    wallpaper.reload()
    followActive(animated: true, then: check)
    refresh()
}
followActive(animated: false)
refresh(all: true)

_ = DistributedNotificationCenter.default().addObserver(
    forName: .init(PeekSettings.changed), object: nil, queue: .main) { _ in wallpaper.reload() }

// Posted by the dispatcher (or an outside script) with the target index, before Rift switches.
let gotoObserver = GotoObserver(count: grid.cols * grid.rows) { index in
    cancelGridDrag()
    // With the window slide on, the slide starts the wallpaper itself so both leave from the same spot.
    if !PeekSettings.load().windowSlideEnabled { wallpaper.move(to: index, ticket: wallpaper.ticket, animated: true) }
    previewRevision += 1
    pendingIndex = index
    peek.preview(index: index)

    // A failed switch or a direct numeric shortcut may never confirm this preview.
    reconciliation?.cancel()
    let revision = previewRevision
    let reconcile = DispatchWorkItem {
        guard revision == previewRevision, pendingIndex != nil else { return }
        pendingIndex = nil
        refresh()
    }
    reconciliation = reconcile
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.40, execute: reconcile)
}

// A manual refresh must not reopen Peek if the user closes it before Rift answers.
CFNotificationCenterAddObserver(
    CFNotificationCenterGetDarwinNotifyCenter(), nil,
    { _, _, _, _, _ in
        DispatchQueue.main.async {
            peek.togglePin()
            viewportTimer?.invalidate()
            viewportTimer = nil
            if peek.pinned {
                viewportTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in refreshViewport() }
            }
            if peek.pinned && !dispatcher.busy { refresh(followUp: false, flash: false) }
        }
    },
    "io.github.0bkoi.wsfx.toggle-peek" as CFString, nil, .deliverImmediately)

// Moving between columns need not change workspace. Only a pinned
// scrolling preview needs extra geometry updates. Reuse existing pictures.
var queryingViewport = false
var viewportTimer: Timer?
func refreshViewport() {
    guard peek.pinned, !dispatcher.busy, !queryingViewport,
          let active = shots.workspaces.first(where: { $0.isActive }), active.isScrolling else { return }
    let index = active.index
    queryingViewport = true
    let ticket = generation
    refreshQueue.async {
        let ws = backend.workspaces()
        DispatchQueue.main.async {
            queryingViewport = false
            guard peek.pinned, !dispatcher.busy, generation == ticket,
                  ws.contains(where: { $0.isActive && $0.index == index }) else { return }
            peek.show(ws, updateHighlight: false, flash: false)
        }
    }
}

/// A drag moves the highlight and the picture of the desktop; Rift switches on release. Workspace events and keyboard navigation
/// take precedence; discard the rest of a superseded physical gesture.
private var dragSession: UInt64?
private var dragOrigin: Int?
private var dragTimeout: Timer?
/// The current stroke is to switch one step and has not done so yet.
private var stepPending = false

func cancelGridDrag() {
    dragTimeout?.invalidate()
    dragTimeout = nil
    guard let origin = dragOrigin else { return }
    dragOrigin = nil
    desktopTransition.endDrag(returning: true)
    peek.releaseDrag(at: pendingIndex ?? activeIndex ?? origin)
}

func handleGridDrag(_ sample: GridDrag) {
    if sample.session != dragSession {
        cancelGridDrag()
        stepPending = false
        if sample.phase == .move, PeekSettings.load()[.swipeMode] == "step" {
            dragSession = sample.session
            stepPending = true
        }
    }
    if stepPending {
        guard sample.phase != .cancel, let direction = sample.step else { return }
        stepPending = false
        dispatcher.swipe(direction)
        return
    }
    if sample.session != dragSession {
        // A stroke begun while a switch is finishing is taken up right after it.
        guard sample.phase == .move, !dispatcher.busy, let active = activeIndex else { return }
        dragSession = sample.session
        dragOrigin = active
        previewRevision += 1
        debugLog("grid drag began at \(active)")
        // The windows may have changed since the last switch: ask before drawing them.
        let session = sample.session
        DispatchQueue.global(qos: .userInteractive).async {
            let ws = backend.workspaces()
            DispatchQueue.main.async {
                guard dragSession == session, dragOrigin == active,
                      ws.first(where: \.isActive)?.index == active else { return }
                shots.setWorkspaces(ws)
                desktopTransition.beginDrag(from: active)
            }
        }
    }
    guard let origin = dragOrigin else { return }
    guard !dispatcher.busy, sample.phase != .cancel,
          let position = sample.position(from: origin, grid: grid, count: shots.workspaces.count) else {
        cancelGridDrag()
        return
    }
    if sample.phase == .end {
        dragTimeout?.invalidate()
        dragTimeout = nil
        dragOrigin = nil
        peek.releaseDrag(at: position.target)
        debugLog("grid drag released \(origin) -> \(position.target)")
        dispatcher.releaseDrag(from: origin, to: position.target)
        desktopTransition.endDrag(returning: position.target == origin)
    } else {
        peek.drag(toColumn: position.x, row: position.y)
        desktopTransition.drag(to: CGPoint(x: position.x, y: position.y))
        // Lost final datagrams or a restarting window manager must never commit.
        if let timer = dragTimeout {
            timer.fireDate = Date(timeIntervalSinceNow: 10)
        } else {
            dragTimeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in cancelGridDrag() }
        }
    }
}

let gridDragReceiver = GridDragReceiver(receive: handleGridDrag)
if gridDragReceiver == nil { debugLog("grid drag socket unavailable") }

app.run()
