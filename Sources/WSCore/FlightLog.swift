import Foundation

/// Timestamped log that survives reboots, for tracking down flicker after the fact.
/// One older generation is kept, so it never grows past about twice the limit.
public enum FlightLog {
    public static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/wsfx.log")
    private static let limit: UInt64 = 2_000_000
    private static let queue = DispatchQueue(label: "wsfx.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// For short-lived processes: wait until queued lines are on disk.
    public static func flush() { queue.sync {} }

    public static func write(_ line: String) {
        let now = Date()
        queue.async {
            let data = Data("\(stamp.string(from: now)) \(line)\n".utf8)
            guard let handle = try? FileHandle(forWritingTo: url) else { try? data.write(to: url); return }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.write(contentsOf: data)
            try? handle.close()
            if size > limit {
                let old = url.appendingPathExtension("1")
                try? FileManager.default.removeItem(at: old)
                try? FileManager.default.moveItem(at: url, to: old)
            }
        }
    }
}
