import CoreGraphics
import Foundation

/// Window bounds and stacking order straight from WindowServer.
///
/// The public `CGWindowList` calls first wait for this process's pending screen update,
/// holding a lock the main thread needs to finish it: both sides stall until a timeout,
/// about 430 ms. These SkyLight calls (private, also used by JankyBorders) do not wait.
enum WindowServer {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Bounds = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> Int32
    private typealias OnScreen = @convention(c) (Int32, Int32, Int32, UnsafeMutablePointer<UInt32>,
                                                 UnsafeMutablePointer<Int32>) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private static let connection = symbol("SLSMainConnectionID", Connection.self)?()
    private static let getBounds = symbol("SLSGetWindowBounds", Bounds.self)
    private static let getOnScreen = symbol("SLSGetOnScreenWindowList", OnScreen.self)

    /// Top-left based global coordinates; nil if the window is gone.
    static func bounds(_ id: UInt32) -> CGRect? {
        guard let connection, let getBounds else { return publicBounds(id) }
        var rect = CGRect.zero
        return getBounds(connection, id, &rect) == 0 ? rect : nil
    }

    /// Front to back. Windows Rift has parked are still listed, in order.
    static func onScreenWindows() -> [UInt32] {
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
}
