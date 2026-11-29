import CoreGraphics
import Testing
@testable import WSCore

@Test func newSlideWaitsForTheSourceToLeave() {
    // A window listed on both sides (carried along) stays; 0 is not a window.
    let out = departingWindows(previous: [9], previousTarget: [8], source: [0, 1, 2], target: [2, 3], continuing: false)
    #expect(out == [1])
}

@Test func turningMidSlideStillWaitsForEarlierWindows() {
    // 1 -> [2, 3], then on to [4]: window 1 and the abandoned destination must both go.
    let second = departingWindows(previous: [1], previousTarget: [2, 3], source: [], target: [4], continuing: true)
    #expect(second == [1, 2, 3])
    // Turning back to where it started: that window is arriving again.
    let back = departingWindows(previous: second, previousTarget: [4], source: [], target: [1], continuing: true)
    #expect(back == [2, 3, 4])
}

@Test func overlayHoldsForLateWindowsButNotForever() {
    #expect(handoff(inPlace: true, secondsAfterEnd: 0) == .takeDown)
    #expect(handoff(inPlace: false, secondsAfterEnd: 0.1) == .wait)
    #expect(handoff(inPlace: false, secondsAfterEnd: 0.46) == .giveUp)
    #expect(handoff(inPlace: true, secondsAfterEnd: 0.46) == .takeDown)
}

@Test func jumpingElsewhereDropsOnlyAConfirmedSlide() {
    #expect(shouldDropSlide(confirmed: true, active: 9, target: 13))
    #expect(!shouldDropSlide(confirmed: true, active: 13, target: 13))
    #expect(!shouldDropSlide(confirmed: false, active: 9, target: 13))
}

@Test func lowResolutionDoesNotReplaceASharpCaptureDuringASlide() {
    #expect(!acceptsCapture(newScale: 1, oldScale: 2, keepSharp: true))
    #expect(acceptsCapture(newScale: 2, oldScale: 2, keepSharp: true))
    #expect(acceptsCapture(newScale: 1, oldScale: 2, keepSharp: false))
    #expect(acceptsCapture(newScale: 1, oldScale: nil, keepSharp: true))
}

@Test func moveTakesTheFocusedWindow() {
    func window(_ id: UInt32, focused: Bool) -> WindowInfo {
        WindowInfo(frame: .zero, bundleID: nil, windowID: id, isFocused: focused)
    }
    let two = Workspace(index: 0, isActive: true, windows: [window(1, focused: false), window(2, focused: true)])
    #expect(two.focusedWindow == 2)
    #expect(Workspace(index: 0, isActive: true, windows: [window(1, focused: false)]).focusedWindow == nil)
}

@Test func offScreenCapturesThatNoLongerFitTheirTileAreTakenAgain() {
    func window(_ id: UInt32, width: CGFloat) -> WindowInfo {
        WindowInfo(frame: CGRect(x: 0, y: 0, width: width, height: 100), bundleID: nil, windowID: id)
    }
    let full = CGSize(width: 100, height: 100), half = CGSize(width: 50, height: 100)
    // 1 was captured while squeezed to half, 2 fits, 3 is on screen, 4 was never captured,
    // 5 does not fill its tile and has been tried.
    let now = [Workspace(index: 0, isActive: false, windows: [window(1, width: 100), window(2, width: 100),
                                                              window(4, width: 100), window(5, width: 100)]),
               Workspace(index: 1, isActive: true, windows: [window(3, width: 100)])]
    let captured: [UInt32: CGSize] = [1: half, 2: full, 3: half, 5: half]
    #expect(staleOffScreen(now, captured: captured, stubborn: [5: full]).map(\.windowID) == [1, 4])
}

@Test func onlyALesserShadowOfTheSameBodyIsHeldBack() {
    let size = CGSize(width: 800, height: 600)
    #expect(shrinksShadow(from: 56, size, to: 34, size))
    #expect(!shrinksShadow(from: 34, size, to: 56, size))
    #expect(!shrinksShadow(from: 56, size, to: 56, size))
    #expect(!shrinksShadow(from: 56, size, to: 34, CGSize(width: 400, height: 600)))
}

@Test func onlyASolidImageCountsAsOpaque() {
    func image(alpha: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: alpha))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return context.makeImage()!
    }
    #expect(isOpaque(image(alpha: 1)))
    #expect(!isOpaque(image(alpha: 0.8)))
}
