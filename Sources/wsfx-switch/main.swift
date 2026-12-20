import Foundation
import WSCore

// usage: wsfx-switch [move] left|right|up|down|goto <1-25>
// What a Rift key binding runs. It only hands the request to wsfx-peek, which decides
// the target, animates and switches. With `move` the focused window comes along. If
// wsfx-peek is not running, or stays silent, this does it by itself, unanimated.
var arguments = Array(CommandLine.arguments.dropFirst())
let move = arguments.first == "move"
if move { arguments.removeFirst() }
guard let wanted = SwitchTarget(arguments: arguments) else {
    FileHandle.standardError.write(Data("usage: wsfx-switch [move] left|right|up|down|goto <number>\n".utf8))
    exit(2)
}
if SwitchRequest.residentIsRunning() {
    let center = DistributedNotificationCenter.default()
    let token = UUID().uuidString
    // wsfx-peek ignores the request after this, so a late one is never acted on twice.
    let expires = ProcessInfo.processInfo.systemUptime + SwitchRequest.patience
    var accepted = false
    let observer = center.addObserver(forName: .init(SwitchRequest.accepted), object: token, queue: .main) { _ in accepted = true }
    let waited = pressTime().map { max(0, Int(-$0.timeIntervalSinceNow * 1000)) } ?? 0
    var request: [String: Any] = ["move": move, "waited": waited, "expires": expires]
    switch wanted {
    case .step(let direction): request["direction"] = direction.rawValue
    case .workspace(let index): request["workspace"] = index
    }
    center.postNotificationName(.init(SwitchRequest.press), object: token, userInfo: request, deliverImmediately: true)
    while !accepted && ProcessInfo.processInfo.systemUptime < expires + 0.05 {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.004))
    }
    center.removeObserver(observer)
    if accepted { exit(0) }
}

let backend = RiftBackend()
let workspaces = backend.workspaces()
guard let active = workspaces.first(where: \.isActive) else { exit(1) }
let target: Int
switch wanted {
case .step(let direction):
    guard let next = PeekSettings.load().grid.neighbor(of: active.index, direction, count: workspaces.count) else { exit(0) }
    target = next
case .workspace(let index):
    guard workspaces.contains(where: { $0.index == index }), index != active.index else { exit(0) }
    target = index
}
let carried = move ? active.focusedWindow : nil
if move && carried == nil { exit(0) }
FlightLog.write("wsfx-peek not answering, switching to \(target) without animation")
FlightLog.flush()
exit(backend.switchWorkspace(to: target, carrying: carried) ? 0 : 1)
