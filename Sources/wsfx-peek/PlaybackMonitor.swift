import AppKit
import IOKit.ps
import WSCore

/// Follows what decides whether a moving wallpaper plays, and reports each change on the
/// main thread. `isVisible` and `pausesOnBattery` are for the owner to set.
final class PlaybackMonitor {
    var state = WallpaperPlayback() {
        didSet { if state != oldValue { onChange?(state) } }
    }
    var onChange: ((WallpaperPlayback) -> Void)?

    init() {
        state.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        state.isOnBattery = Self.onBattery

        let workspace = NSWorkspace.shared.notificationCenter
        follow(workspace, NSWorkspace.screensDidSleepNotification) { $0.isScreenAsleep = true }
        follow(workspace, NSWorkspace.screensDidWakeNotification) { $0.isScreenAsleep = false }
        follow(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.isSwitchedOut = true }
        follow(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.isSwitchedOut = false }
        let distributed = DistributedNotificationCenter.default()
        follow(distributed, .init("com.apple.screenIsLocked")) { $0.isLocked = true }
        follow(distributed, .init("com.apple.screenIsUnlocked")) { $0.isLocked = false }
        follow(.default, .NSProcessInfoPowerStateDidChange) { $0.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }

        // Lives as long as the program, as the one wallpaper does.
        let me = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PlaybackMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.state.isOnBattery = PlaybackMonitor.onBattery
        }, me)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func follow(_ center: NotificationCenter, _ name: Notification.Name,
                        _ change: @escaping (inout WallpaperPlayback) -> Void) {
        _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { change(&self.state) }
        }
    }

    private static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let kind = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return kind as String == kIOPMBatteryPowerKey
    }
}
