import AppKit

/// Blurs whatever is behind a window's visible pixels, with an adjustable radius, which
/// `NSVisualEffectView` cannot do. A private SkyLight call that terminals use for their
/// translucent backgrounds; if a system update removes it, windows are just not blurred.
enum BackgroundBlur {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetRadius = @convention(c) (Int32, Int32, Int32) -> Int32

    private static let functions: (Connection, SetRadius)? = {
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        guard let library = dlopen(path, RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"),
              let radius = dlsym(library, "SLSSetWindowBackgroundBlurRadius") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(radius, to: SetRadius.self))
    }()

    static func set(_ radius: Int, on window: NSWindow) {
        guard let (connection, setRadius) = functions, window.windowNumber > 0 else { return }
        _ = setRadius(connection(), Int32(window.windowNumber), Int32(radius))
    }
}
