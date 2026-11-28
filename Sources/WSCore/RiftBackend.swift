import Foundation
import CoreGraphics

/// Talks to Rift through rift-cli. Events arrive as a Darwin notification posted by a
/// CLI subscription, so nothing is polled and no child process stays alive.
public final class RiftBackend: WorkspaceBackend {
    public static let changed = "io.github.0bkoi.wsfx.changed"
    public let notification: String
    /// Launched from Finder or Rift, the programs have no useful PATH, so look where
    /// Homebrew (Apple Silicon, Intel) and cargo put it.
    private let cli: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let places = ["/opt/homebrew/bin/rift-cli", "/usr/local/bin/rift-cli", home + "/.cargo/bin/rift-cli"]
        return places.first { FileManager.default.isExecutableFile(atPath: $0) } ?? places[0]
    }()
    private var handler: (() -> Void)?

    public init(notification: String = RiftBackend.changed) { self.notification = notification }

    /// Subscribes once; unsub-cli is per event (it would also drop SketchyBar's), so never undone.
    public func subscribe(onChange: @escaping () -> Void) {
        handler = onChange
        let list = run(["subscribe", "list-cli"]) ?? ""
        if !list.contains(notification) {
            _ = run(["subscribe", "cli", "--event", "workspace_changed", "--command", "/bin/sh",
                     "--args", "-c", "--args", "notifyutil -p \(notification)"])
        }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let me = Unmanaged<RiftBackend>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async { me.handler?() }
            },
            notification as CFString, nil, .deliverImmediately)
    }

    /// All workspaces as Rift reports them (index, active flag, window frames).
    public func workspaces() -> [Workspace] {
        guard let out = run(["query", "workspaces"]), let data = out.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { w in
            guard let index = w["index"] as? Int else { return nil }
            let frames: [WindowInfo] = (w["windows"] as? [[String: Any]] ?? []).compactMap { win in
                guard let f = win["frame"] as? [String: Any], let o = f["origin"] as? [String: Double],
                      let s = f["size"] as? [String: Double] else { return nil }
                let rect = CGRect(x: o["x"] ?? 0, y: o["y"] ?? 0, width: s["width"] ?? 0, height: s["height"] ?? 0)
                return WindowInfo(frame: rect, bundleID: win["bundle_id"] as? String,
                                  windowID: UInt32(win["window_server_id"] as? Int ?? 0),
                                  isFocused: (win["is_focused"] as? Bool) == true)
            }
            return Workspace(index: index, isActive: (w["is_active"] as? Bool) == true, windows: frames)
        }
    }

    /// Index of the active virtual workspace (0-based), if Rift answers.
    public func activeIndex() -> Int? {
        guard let out = run(["query", "workspaces"]),
              let data = out.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return nil }
        return list.first { ($0["is_active"] as? Bool) == true }?["index"] as? Int
    }

    /// Starts switching to `index`, taking `window` along if given; `completion` is called
    /// off the main queue.
    @discardableResult
    public func switchProcess(to index: Int, carrying window: UInt32? = nil,
                              completion: ((Bool) -> Void)? = nil) -> Process? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cli)
        p.arguments = window.map { ["execute", "workspace", "move-window", "--follow", String(index), String($0)] }
            ?? ["execute", "workspace", "switch", String(index)]
        p.standardOutput = FileHandle.nullDevice
        if let completion { p.terminationHandler = { completion($0.terminationStatus == 0) } }
        do { try p.run() } catch { return nil }
        return p
    }

    private func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cli)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
