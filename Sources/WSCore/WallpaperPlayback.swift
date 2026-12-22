import Foundation
import UniformTypeIdentifiers

/// Whether a video wallpaper and particles move. They stop where they are when nobody can see
/// them and when power is short.
public struct WallpaperPlayback: Equatable {
    /// Some of the desktop shows: not all behind a full screen window, for one.
    public var isVisible = true
    public var isScreenAsleep = false
    public var isLocked = false
    /// Another user's session is on the screen.
    public var isSwitchedOut = false
    public var isLowPower = false
    public var isOnBattery = false
    public var pausesOnBattery = false

    public init() {}

    public var plays: Bool {
        isVisible && !isScreenAsleep && !isLocked && !isSwitchedOut && !isLowPower
            && !(isOnBattery && pausesOnBattery)
    }

    /// Told by the file's extension.
    public static func isVideo(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .movie) == true
    }
}
