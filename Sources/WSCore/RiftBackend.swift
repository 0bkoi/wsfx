import Foundation
import CoreGraphics

/// Talks to Rift through rift-cli. Events arrive as a Darwin notification posted by a
/// CLI subscription, so nothing is polled and no child process stays alive.
public final class RiftBackend: WorkspaceBackend {
    public static let changed = "io.github.0bkoi.wsfx.changed"
    public let notification: String
    /// Launched from Finder or Rift, the programs have no useful PATH, so look where
    /// Homebrew (Apple Silicon, Intel) and cargo put it.
    private let command: BackendCommand
    private var handler: (() -> Void)?

    public init(notification: String = RiftBackend.changed, executable: String? = nil) {
        self.notification = notification
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let places = ["/opt/homebrew/bin/rift-cli", "/usr/local/bin/rift-cli", home + "/.cargo/bin/rift-cli"]
        command = BackendCommand(executable: executable
            ?? places.first { FileManager.default.isExecutableFile(atPath: $0) } ?? places[0])
    }

    /// Subscribes once; unsub-cli is per event (it would also drop SketchyBar's), so never undone.
    public func subscribe(onChange: @escaping () -> Void) {
        handler = onChange
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let me = Unmanaged<RiftBackend>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async { me.handler?() }
            },
            notification as CFString, nil, .deliverImmediately)
        DispatchQueue.global(qos: .utility).async { [command, notification] in
            // Rift may still be starting: try a few times before giving up.
            for attempt in 0..<5 {
                if attempt > 0 { Thread.sleep(forTimeInterval: 2) }
                guard let list = command.run(["subscribe", "list-cli"]) else { continue }
                if String(decoding: list, as: UTF8.self).contains(notification) { return }
                // Through sh: Rift appends the event's JSON as one more argument, which
                // notifyutil rejects and a `sh -c` script ignores.
                if command.run(["subscribe", "cli", "--event", "workspace_changed", "--command", "/bin/sh",
                                "--args", "-c", "--args", "notifyutil -p \(notification)"]) != nil { return }
            }
            FlightLog.write("could not subscribe to Rift's workspace_changed")
        }
    }

    /// All workspaces as Rift reports them (index, active flag, window frames).
    public func workspaces() -> [Workspace] {
        guard let data = command.run(["query", "workspaces"]),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { w in
            guard let index = w["index"] as? Int else { return nil }
            let frames: [WindowInfo] = (w["windows"] as? [[String: Any]] ?? []).compactMap { win in
                guard let f = win["frame"] as? [String: Any], let o = f["origin"] as? [String: Double],
                      let s = f["size"] as? [String: Double] else { return nil }
                let rect = CGRect(x: o["x"] ?? 0, y: o["y"] ?? 0, width: s["width"] ?? 0, height: s["height"] ?? 0)
                let position = win["layout_position"] as? [String: Any]
                let column = win["is_floating"] as? Bool == true ? nil : position?["column"] as? Int
                return WindowInfo(frame: rect, bundleID: win["bundle_id"] as? String,
                                  windowID: UInt32(exactly: win["window_server_id"] as? Int ?? 0) ?? 0,
                                  isFocused: (win["is_focused"] as? Bool) == true, column: column,
                                  title: win["title"] as? String ?? "")
            }
            return Workspace(index: index, isActive: (w["is_active"] as? Bool) == true,
                             windows: frames, isScrolling: (w["layout_mode"] as? String) == "scrolling")
        }
    }

    /// Index of the active virtual workspace (0-based), if Rift answers.
    public func activeIndex() -> Int? {
        guard let data = command.run(["query", "workspaces"]),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return nil }
        return list.first { ($0["is_active"] as? Bool) == true }?["index"] as? Int
    }

    public func switchWorkspace(to index: Int, carrying window: UInt32?) -> Bool {
        let arguments = window.map { ["execute", "workspace", "move-window", "--follow", String(index), String($0)] }
            ?? ["execute", "workspace", "switch", String(index)]
        return command.run(arguments) != nil
    }
}
