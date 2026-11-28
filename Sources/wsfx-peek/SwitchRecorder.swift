import AppKit
import WSCore

/// Watches where the real windows are for a short while around each switch and logs
/// every move, flagging any that goes back on or off screen a second time.
final class SwitchRecorder {
    private let queue = DispatchQueue(label: "wsfx.recorder", qos: .utility)
    private let lock = NSLock()
    private var generation = 0

    /// A newer switch ends the previous recording: its moves are expected ones.
    func record(_ ids: [UInt32], seconds: Double, label: String) {
        lock.lock(); generation += 1; let mine = generation; lock.unlock()
        FlightLog.write("switch \(label) windows=\(ids)")
        guard !ids.isEmpty, let screen = NSScreen.screens.first else { return }
        let area = CGRect(origin: .zero, size: screen.frame.size)
        queue.async {
            let start = ProcessInfo.processInfo.systemUptime
            var detector = BounceDetector()
            var last: [UInt32: CGRect] = [:]
            while ProcessInfo.processInfo.systemUptime - start < seconds {
                self.lock.lock(); let current = self.generation; self.lock.unlock()
                guard current == mine else { return }
                for id in ids {
                    guard let frame = WindowShots.windowBounds(id), frame != last[id] else { continue }
                    last[id] = frame
                    let bounced = detector.observe(id, visible: isShowing(frame, on: area))
                    let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                    FlightLog.write("\(bounced ? "BOUNCE" : "move") +\(ms)ms id=\(id) x=\(Int(frame.minX)) y=\(Int(frame.minY))")
                }
                usleep(8000)
            }
        }
    }
}
