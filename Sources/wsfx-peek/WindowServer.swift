import CoreGraphics
import Foundation

/// Window bounds, stacking order and pictures straight from WindowServer.
///
/// Window lists, `CGWindowList` and `onScreenWindows` alike, first wait for this process's
/// pending screen update, whichever connection asks, holding a lock the main thread needs
/// to finish it: off the main thread both sides stall until a timeout, about 430 ms. Ask
/// for them on the main thread. Bounds, owners and pictures do not wait; they go through
/// a connection of their own (private SkyLight calls, also used by JankyBorders and yabai).
enum WindowServer {
    private typealias Bounds = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32
    private typealias OnScreen = @convention(c) (Int32, Int32, Int32, UnsafeMutablePointer<UInt32>,
                                                 UnsafeMutablePointer<Int32>) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private typealias Capture = @convention(c) (Int32, UnsafeMutablePointer<UInt32>, UInt32, UInt32) -> Unmanaged<CFArray>?
    private typealias Owner = @convention(c) (Int32, UInt32, UnsafeMutablePointer<Int32>) -> Int32
    private typealias ConnectionPID = @convention(c) (Int32, UnsafeMutablePointer<pid_t>) -> Int32
    private typealias NewConnection = @convention(c) (Int32, UnsafeMutablePointer<Int32>) -> Int32

    private static let getBounds = symbol("SLSGetWindowBounds", Bounds.self)
    private static let getOnScreen = symbol("SLSGetOnScreenWindowList", OnScreen.self)
    private static let captureWindows = symbol("SLSHWCaptureWindowList", Capture.self)
    private static let getOwner = symbol("SLSGetWindowOwner", Owner.self)
    private static let getConnectionPID = symbol("SLSConnectionGetPID", ConnectionPID.self)
    private typealias MainConnection = @convention(c) () -> Int32
    /// The connection this process's own windows are on.
    static let mainConnection = symbol("SLSMainConnectionID", MainConnection.self)?()
    private static let connection: Int32? = {
        var id: Int32 = 0
        guard let make = symbol("SLSNewConnection", NewConnection.self), make(0, &id) == 0 else { return nil }
        return id
    }()

    /// Top-left based global coordinates; nil if the window is gone.
    static func bounds(_ id: UInt32) -> CGRect? {
        guard let connection, let getBounds else { return publicBounds(id) }
        var rect = CGRect.zero
        return getBounds(connection, id, &rect) == 0 ? rect : nil
    }

    /// Front to back. Windows Rift has parked are still listed, in order. Main thread only.
    @MainActor static func onScreenWindows() -> [UInt32] {
        if let connection, let getOnScreen {
            var list = [UInt32](repeating: 0, count: 1024)
            var count: Int32 = 0
            if getOnScreen(connection, 0, Int32(list.count), &list, &count) == 0 { return Array(list.prefix(Int(count))) }
        }
        let info = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return info.compactMap { $0[kCGWindowNumber as String] as? UInt32 }
    }

    private static func publicBounds(_ id: UInt32) -> CGRect? {
        var raw = UnsafeRawPointer(bitPattern: UInt(id))
        guard let list = CFArrayCreate(nil, &raw, 1, nil),
              let info = (CGWindowListCreateDescriptionFromArray(list) as? [[String: Any]])?.first,
              let dict = info[kCGWindowBounds as String] as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: dict as CFDictionary)
    }

    /// The window alone, without its shadow, also when Rift has parked it off screen;
    /// in the display's colour space, at its backing scale if `sharp`, else one pixel per point.
    ///
    /// Not through ScreenCaptureKit, which has the permission daemon checked about four
    /// times per picture: switching fast, that brought the daemon down, and with it every
    /// capture on the system for ten seconds. This is checked once. Synchronous, 10-30 ms.
    static func capture(_ id: UInt32, sharp: Bool) -> CGImage? {
        guard let connection, let captureWindows else { return nil }
        var id = id
        // Ignore the screen's clip (parked windows), and the resolution asked for.
        let options: UInt32 = (1 << 11) | (sharp ? 1 << 8 : 1 << 9)
        let images = captureWindows(connection, &id, 1, options)?.takeRetainedValue() as? [CGImage]
        return images?.first
    }

    /// The part of the screen in `area` (top-left based) with only these windows on it, at
    /// backing scale. Unlike `capture`, glass shows what is behind it. Synchronous, 15-45 ms.
    static func composite(_ ids: [UInt32], in area: CGRect) -> CGImage? {
        var raw = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let compositeWindows, let list = CFArrayCreate(nil, &raw, raw.count, nil) else { return nil }
        return compositeWindows(area, list, CGWindowImageOption.bestResolution.rawValue)?.takeRetainedValue()
    }
    // Public, but no longer in the macOS 15 SDK.
    private typealias Composite = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
    private static let compositeWindows = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray")
        .map { unsafeBitCast($0, to: Composite.self) }

    /// The process that owns window `id`.
    static func owner(_ id: UInt32) -> pid_t? {
        guard let connection, let getOwner, let getConnectionPID else { return nil }
        var owner: Int32 = 0
        var pid: pid_t = 0
        guard getOwner(connection, id, &owner) == 0, getConnectionPID(owner, &pid) == 0 else { return nil }
        return pid
    }
}
