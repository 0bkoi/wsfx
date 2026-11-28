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
