import CoreGraphics

/// The window slide's decisions, kept apart from AppKit so they can be tested.

/// Windows the slide must see leave before handing back. A turn mid-slide also waits
/// for the destination it is abandoning, on top of everything it was already waiting for.
public func departingWindows(previous: Set<UInt32>, previousTarget: [UInt32], source: [UInt32],
                             target: [UInt32], continuing: Bool) -> Set<UInt32> {
    var out = continuing ? previous.union(previousTarget) : Set(source)
    out.subtract(target)
    out.remove(0)
    return out
}

public enum Handoff: Equatable { case wait, takeDown, giveUp }

/// Rift answers before slow apps have moved their windows: hold the finished picture
/// until they have, but not for long.
public func handoff(inPlace: Bool, secondsAfterEnd: Double, limit: Double = 0.45) -> Handoff {
    if inPlace { return .takeDown }
    return secondsAfterEnd < limit ? .wait : .giveUp
}

/// A switch made by other means leaves the slide waiting for windows that never come.
/// Before Rift confirms, another workspace being active is expected.
public func shouldDropSlide(confirmed: Bool, active: Int, target: Int) -> Bool {
    confirmed && active != target
}

/// While a slide draws a window sharp, a lower resolution capture must not replace it.
public func acceptsCapture(newScale: Double, oldScale: Double?, keepSharp: Bool) -> Bool {
    !keepSharp || newScale >= (oldScale ?? 0)
}

/// Whether a capture shows the same window body with less shadow around it, judged by the
/// margin left of the body. A resized window is a different picture and not compared.
public func shrinksShadow(from oldMargin: CGFloat, _ oldSize: CGSize, to newMargin: CGFloat, _ newSize: CGSize) -> Bool {
    oldSize == newSize && newMargin < oldMargin - 1
}
