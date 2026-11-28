import Foundation

/// Listens for `io.github.0bkoi.wsfx.goto.<n>`, posted before Rift is asked to switch (by wsfx-peek's dispatcher, or an outside script that switches by itself),
/// so every wsfx piece can start moving without waiting for Rift's own event. Keep a reference alive.
public final class GotoObserver {
    public static let prefix = "io.github.0bkoi.wsfx.goto."
    private let handler: (Int) -> Void

    /// `handler` runs on the main queue.
    public init(count: Int, handler: @escaping (Int) -> Void) {
        self.handler = handler
        for n in 0..<count {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, name, _, _ in
                    guard let observer, let raw = name?.rawValue as String?,
                          let n = Int(raw.dropFirst(GotoObserver.prefix.count)) else { return }
                    let me = Unmanaged<GotoObserver>.fromOpaque(observer).takeUnretainedValue()
                    DispatchQueue.main.async { me.handler(n) }
                },
                (GotoObserver.prefix + "\(n)") as CFString, nil, .deliverImmediately)
        }
    }
}
