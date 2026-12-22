import AppKit
import AVFoundation

/// A video that repeats without sound.
final class WallpaperVideo {
    let path: String
    let layer: AVPlayerLayer
    private let player = AVQueuePlayer()
    private let looper: AVPlayerLooper

    init(path: String) {
        self.path = path
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: URL(fileURLWithPath: path)))
        player.isMuted = true
        // Otherwise the screen would never go to sleep.
        player.preventsDisplaySleepDuringVideoPlayback = false
        layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
    }

    var plays = false {
        didSet {
            guard plays != oldValue else { return }
            if plays { player.play() } else { player.pause() }
        }
    }

    /// The first frame, for where the wallpaper is drawn still. Nil if the file cannot be played.
    static func firstFrame(of path: String) -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        generator.appliesPreferredTrackTransform = true
        guard let frame = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return NSImage(cgImage: frame, size: CGSize(width: frame.width, height: frame.height))
    }
}
