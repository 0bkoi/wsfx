import Foundation

/// Tells Peek which image the wallpaper process is showing, and how far it is enlarged.
public enum WallpaperInfo {
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/wsfx-wallpaper")

    public static func publish(path: String, scale: Double) {
        try? "\(path)\n\(scale)\n".write(to: url, atomically: true, encoding: .utf8)
    }

    public static func current() -> (path: String, scale: Double)? {
        guard let lines = try? String(contentsOf: url, encoding: .utf8).split(separator: "\n"),
              lines.count == 2, let scale = Double(lines[1]), scale >= 1 else { return nil }
        return (String(lines[0]), scale)
    }
}
