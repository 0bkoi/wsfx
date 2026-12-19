/// An sRGB color, written `#RRGGBB` in the settings file.
public struct RGB: Equatable {
    public let red, green, blue: Double

    public init?(_ text: String) {
        let digits = text.hasPrefix("#") ? text.dropFirst() : Substring(text)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16) else { return nil }
        red = Double(value >> 16 & 0xff) / 255
        green = Double(value >> 8 & 0xff) / 255
        blue = Double(value & 0xff) / 255
    }

    /// Whether dark text reads better on it than white.
    public var isLight: Bool { 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.5 }
}

/// Colors shared by the overview map and the settings panel.
public struct PanelColors: Equatable {
    public let accent: RGB
    /// Nil unless set: the map and the panel then keep their own dark backgrounds.
    public let background: RGB?
    public var isLight: Bool { background?.isLight ?? false }
}

public extension PeekSettings {
    var colors: PanelColors {
        PanelColors(accent: color("accentColor") ?? RGB("#0DB7D4")!, background: color("backgroundColor"))
    }
}
