import CoreGraphics

/// The border window drawn around `window`: centred on it and the same amount larger on
/// every side. Windows parked on top of each other have identical borders, so it does not
/// matter which of several fits.
public func borderWindow(around window: CGRect, among borders: [(id: UInt32, frame: CGRect)]) -> (id: UInt32, outset: CGFloat)? {
    for border in borders {
        let outset = (border.frame.width - window.width) / 2
        if outset > 0, outset <= 40,
           abs(border.frame.height - window.height - 2 * outset) <= 2,
           abs(border.frame.midX - window.midX) <= 1.5, abs(border.frame.midY - window.midY) <= 1.5 {
            return (border.id, outset)
        }
    }
    return nil
}
