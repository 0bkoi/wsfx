import Foundation
import WSCore

// usage: wsfx-switch [move] left|right|up|down
// What a Rift key binding runs. It only hands the direction to wsfx-peek, which decides
// the target, animates and switches. With `move` the focused window comes along. If
// wsfx-peek is not running, or stays silent, this does it by itself, unanimated.
var arguments = Array(CommandLine.arguments.dropFirst())
let move = arguments.first == "move"
if move { arguments.removeFirst() }
guard let direction = arguments.first.flatMap(Direction.init) else {
    FileHandle.standardError.write(Data("usage: wsfx-switch [move] left|right|up|down\n".utf8))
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
    center.postNotificationName(.init(SwitchRequest.press), object: token,
        userInfo: ["direction": direction.rawValue, "move": move, "waited": waited, "expires": expires], deliverImmediately: true)
    while !accepted && ProcessInfo.processInfo.systemUptime < expires + 0.05 {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.004))
    }
    center.removeObserver(observer)
    if accepted { exit(0) }
}

let backend = RiftBackend()
let workspaces = backend.workspaces()
guard let active = workspaces.first(where: \.isActive),
      let target = PeekSettings.load().grid.neighbor(of: active.index, direction, count: workspaces.count) else { exit(0) }
let carried = move ? active.focusedWindow : nil
if move && carried == nil { exit(0) }
FlightLog.write("wsfx-peek not answering, switching to \(target) without animation")
FlightLog.flush()
exit(backend.switchProcess(to: target, carrying: carried).map { $0.waitUntilExit(); return $0.terminationStatus } ?? 1)
