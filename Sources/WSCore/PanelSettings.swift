/// The settings the panel offers. Key, label, range and default are stated here once:
/// the programs read their values through these and the panel builds its controls from
/// the lists, so a new setting is one entry here plus the code that uses it.
public struct NumberSetting {
    public let key: String
    public let title: String
    public let unit: String
    public let range: ClosedRange<Double>
    public let fallback: Double
}

public struct ToggleSetting {
    public let key: String
    public let title: String
    public var fallback = false
}

public extension NumberSetting {
    static var slideMs: NumberSetting { SwitchStyle.slide.duration }
    static let blindsSlats = NumberSetting(key: "blindsSlats", title: "Number of slats", unit: "", range: 4...30, fallback: 12)
    static let slideGap = NumberSetting(key: "slideGapPoints", title: "Gap between workspaces", unit: "pt", range: 0...800, fallback: 96)
    /// How far the desktop goes along with a four-finger drag before release; 0 moves only the map.
    static let dragFollow = NumberSetting(key: "dragFollowPercent", title: "Follow finger drags", unit: "%", range: 0...100, fallback: 100)
    /// How long the picture moves before Rift is asked to switch under it.
    static let switchLead = NumberSetting(key: "switchLeadMs", title: "Switch head start", unit: "ms", range: 0...250, fallback: 60)

    /// How far the wallpaper is enlarged; the margin is what parallax moves through.
    static let wallpaperZoom = NumberSetting(key: "wallpaperZoomPercent", title: "Zoom (parallax travel)", unit: "%",
                                             range: 100...130, fallback: 112)
    static let particleAmount = NumberSetting(key: "wallpaperParticleAmount", title: "Amount", unit: "%", range: 20...300, fallback: 100)
    /// Every step redraws the desktop, so this is what particles cost.
    static let particleRate = NumberSetting(key: "wallpaperParticleRate", title: "Frame rate", unit: "fps", range: 10...60, fallback: 20)

    /// The panel's own looks.
    static let panelOpacity = NumberSetting(key: "panelOpacity", title: "Background opacity", unit: "%", range: 10...100, fallback: 55)
    static let panelBlur = NumberSetting(key: "panelBlur", title: "Blur radius", unit: "pt", range: 0...60, fallback: 12)

    static let appearance = [panelOpacity, panelBlur]
    static var all: [NumberSetting] {
        SwitchStyle.allCases.flatMap { [$0.duration] + $0.numbers } + [switchLead, wallpaperZoom, particleAmount, particleRate] + appearance
    }
}

public extension ToggleSetting {
    /// The three effects, each of which can be turned off on its own.
    static let slide = ToggleSetting(key: "slideEnabled", title: "Workspace slide", fallback: true)
    static let peek = ToggleSetting(key: "peekEnabled", title: "Overview map (peek)", fallback: true)
    /// Whether the cells of the overview map have the wallpaper behind their windows.
    static let peekWallpaper = ToggleSetting(key: "peekWallpaper", title: "Wallpaper in cells", fallback: true)
    /// Off, the macOS wallpaper is left alone and the slide draws a capture of it.
    static let wallpaper = ToggleSetting(key: "wallpaperEnabled", title: "wsfx wallpaper", fallback: true)
    static let parallax = ToggleSetting(key: "parallaxEnabled", title: "Wallpaper parallax", fallback: true)
    /// For a video or particles; an image alone costs nothing.
    static let pauseOnBattery = ToggleSetting(key: "wallpaperPauseOnBattery", title: "Pause motion on battery")

    /// Start a slide from the last captures however old, and swap in new ones as they
    /// arrive, instead of waiting for a capture when they are older than 2 s.
    static let startFromOldCapture = ToggleSetting(key: "startFromOldCapture", title: "Start from old captures")
    /// Log where real windows move around each switch, for chasing flicker.
    static let recordWindowMoves = ToggleSetting(key: "recordWindowMoves", title: "Record window moves (flicker)")

    static let all = [slide, peek, peekWallpaper, wallpaper, parallax, pauseOnBattery, startFromOldCapture, recordWindowMoves]
}

/// Control points of the slide's cubic bezier, edited by dragging in the panel.
public enum SlideCurve {
    public static let key = "slideCurve"
    public static let fallback = [0.45, 0, 0.25, 1]
}


/// A setting that is one of a few words.
public struct ChoiceSetting {
    public let key: String
    public let title: String
    /// Stored word and label; the first is the default.
    public let options: [(value: String, title: String)]
    public var fallback: String { options[0].value }

    public static let blindsDirection = ChoiceSetting(key: "blindsDirection", title: "Slats", options: [
        ("follow", "Follow"), ("horizontal", "Horizontal"), ("vertical", "Vertical")])
    public static let circleOrigin = ChoiceSetting(key: "circleOrigin", title: "Grows from", options: [
        ("edge", "Edge"), ("center", "Center")])
    /// `drag` goes anywhere and switches on release; `step` switches to the neighbour at
    /// once, one per stroke.
    public static let swipeMode = ChoiceSetting(key: "swipeMode", title: "Swipe", options: [
        ("drag", "Drag anywhere"), ("step", "One step")])
    public static let particles = ChoiceSetting(key: "wallpaperParticles", title: "Particles",
                                                options: ParticleStyle.allCases.map { ($0.rawValue, $0.rawValue.capitalized) })
    public static let all = [blindsDirection, circleOrigin, swipeMode, particles]
}

/// What drifts over the wallpaper.
public enum ParticleStyle: String, CaseIterable {
    case off, bubbles, snow, fireflies
}

/// How a switch is drawn. Each style states its own settings here; the panel shows
/// those of the style chosen. Every style has a duration and a timing curve.
public enum SwitchStyle: String, CaseIterable {
    case slide, dissolve, blinds, cover, circle, cube
    public static let key = "slideEffect"
    public var title: String { rawValue.capitalized }

    public var duration: NumberSetting {
        let fallback: Double = switch self {
        case .slide: 260
        case .dissolve: 350
        case .cover: 400
        case .blinds, .circle: 500
        case .cube: 600
        }
        // The slide's key is older than the other styles.
        return NumberSetting(key: self == .slide ? "windowSlideMs" : "\(rawValue)Ms",
                             title: "Duration", unit: "ms", range: self == .slide ? 80...800 : 80...1200, fallback: fallback)
    }

    public var curveKey: String { "\(rawValue)Curve" }

    public var curveFallback: [Double] {
        switch self {
        case .slide: SlideCurve.fallback
        case .cover: [0.2, 0.8, 0.2, 1]
        default: [0.4, 0, 0.2, 1]
        }
    }

    public var numbers: [NumberSetting] {
        switch self {
        case .slide: [.slideGap, .dragFollow]
        case .blinds: [.blindsSlats]
        default: []
        }
    }

    public var choices: [ChoiceSetting] {
        switch self {
        case .blinds: [.blindsDirection]
        case .circle: [.circleOrigin]
        default: []
        }
    }
}
