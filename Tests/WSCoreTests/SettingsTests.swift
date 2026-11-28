import Foundation
import Testing
@testable import WSCore

@Test func windowSlideNeedsBothSwitches() {
    #expect(PeekSettings(values: ["transitionMs": 120, "windowSlideMs": 260]).windowSlideEnabled)
    #expect(!PeekSettings(values: ["transitionMs": 0, "windowSlideMs": 260]).windowSlideEnabled)
    #expect(!PeekSettings(values: ["transitionMs": 120, "windowSlideMs": 0]).windowSlideEnabled)
    #expect(!PeekSettings(values: [:]).windowSlideEnabled)
}

@Test func badValuesFallBack() {
    let settings = PeekSettings(values: ["speed": true, "slideCurve": [2, 0, 0.25, 1], "short": [0.1, 0.2]])
    #expect(settings["speed"] == nil)
    #expect(settings.curve("slideCurve", fallback: [0, 0, 1, 1]) == [0, 0, 1, 1])
    #expect(settings.curve("short", fallback: [0, 0, 1, 1]) == [0, 0, 1, 1])
}

@Test func validCurveIsUsed() {
    let settings = PeekSettings(values: ["slideCurve": [0.45, 0, 0.25, 1]])
    #expect(settings.curve("slideCurve", fallback: [0, 0, 1, 1]) == [0.45, 0, 0.25, 1])
}

@Test func windowRecordingIsOffUnlessAskedFor() {
    #expect(!PeekSettings(values: [:])[.recordWindowMoves])
    #expect(!PeekSettings(values: ["recordWindowMoves": 0])[.recordWindowMoves])
    #expect(PeekSettings(values: ["recordWindowMoves": 1])[.recordWindowMoves])
    #expect(!PeekSettings(values: [:])[.startFromOldCapture])
    #expect(PeekSettings(values: ["startFromOldCapture": 1])[.startFromOldCapture])
}

@Test func numberSettingsStayInRangeAndHaveDefaults() {
    #expect(PeekSettings(values: [:])[.slideMs] == 260)
    #expect(PeekSettings(values: ["windowSlideMs": 348])[.slideMs] == 348)
    #expect(PeekSettings(values: ["windowSlideMs": 5000])[.slideMs] == 800)
    #expect(PeekSettings(values: ["switchLeadMs": -3])[.switchLead] == 0)
}

@Test func effectsAreOnUnlessTurnedOff() {
    let defaults = PeekSettings(values: [:])
    #expect(defaults[.slide] && defaults[.peek] && defaults[.parallax])
    #expect(!PeekSettings(values: ["peekEnabled": 0])[.peek])
    let slide: [String: Any] = ["transitionMs": 120, "windowSlideMs": 300]
    #expect(PeekSettings(values: slide).windowSlideEnabled)
    #expect(!PeekSettings(values: slide.merging(["slideEnabled": 0]) { $1 }).windowSlideEnabled)
}

@Test func stillWallpaperRestsInTheMiddle() {
    var placement = WallpaperPlacement(grid: Grid(cols: 5, rows: 5), screenSize: CGSize(width: 1000, height: 800), scale: 1.25)
    let middle = placement.position(of: 12)
    #expect(placement.position(of: 0) != middle)
    placement.moves = false
    #expect(placement.position(of: 0) == middle)
    #expect(placement.position(of: 24) == middle)
}

@Test func gridComesFromSettingsAndDefaultsToFiveByFive() {
    #expect(PeekSettings(values: [:]).grid.cols == 5)
    #expect(PeekSettings(values: ["gridColumns": 3, "gridRows": 2]).grid.cols == 3)
    #expect(PeekSettings(values: ["gridColumns": 3, "gridRows": 2]).grid.rows == 2)
    #expect(PeekSettings(values: ["gridColumns": 0]).grid.cols == 1)
}
