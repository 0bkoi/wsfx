/// Which workspace the wallpaper is at, and who may move it there.
///
/// While a window slide runs, it alone moves the wallpaper: its two copies share one path,
/// and anything else would pull the desktop's copy off it. Rift is asked asynchronously,
/// so an answer can also arrive after the slide that made it out of date. Take `ticket`
/// before asking and hand it back with the answer.
public struct WallpaperCamera {
    public private(set) var index = 0
    public private(set) var isSliding = false
    /// Counts the starts and ends of slides.
    public private(set) var ticket = 0

    public init() {}

    /// A slide starts, or turns towards another workspace.
    public mutating func slide(to index: Int) {
        self.index = index
        isSliding = true
        ticket += 1
    }

    /// False if there was no slide to end.
    public mutating func endSlide() -> Bool {
        guard isSliding else { return false }
        isSliding = false
        ticket += 1
        return true
    }

    /// Where Rift says we are. False if the answer is to be ignored.
    public mutating func report(_ index: Int, ticket asked: Int) -> Bool {
        guard !isSliding, asked == ticket else { return false }
        self.index = index
        return true
    }
}
