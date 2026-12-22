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

@Test func particlesAreOffUnlessAskedFor() {
    #expect(PeekSettings(values: [:])[.particles] == ParticleStyle.off.rawValue)
    #expect(PeekSettings(values: ["wallpaperParticles": "confetti"])[.particles] == ParticleStyle.off.rawValue)
    #expect(PeekSettings(values: PeekSettings.flattened(["wallpaper": ["particles": "snow"]]))[.particles] == "snow")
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

@Test func groupedSettingsAreReadByTheirKeys() {
    let file: [String: Any] = ["slide": ["enabled": 0, "durationMs": 300], "wallpaper": ["image": "/a.jpg"],
                               "windowSlideMs": 500, "peekEnabled": 0]
    let settings = PeekSettings(values: PeekSettings.flattened(file))
    #expect(!settings[.slide])
    #expect(settings[.slideMs] == 300)   // the grouped value wins
    #expect(!settings[.peek])            // files from before the groups still work
    #expect(settings.wallpaperPath == "/a.jpg")
}

@Test func savingMovesOldKeysIntoTheirGroups() throws {
    let old = Data(#"{"windowSlideMs":443,"speed":3,"mine":1,"slide":{"note":"kept"}}"#.utf8)
    let saved = try #require(PeekSettings.updated(old, changes: ["parallaxEnabled": 0]))
    let file = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
    #expect(file["windowSlideMs"] == nil && file["speed"] == nil)
    #expect((file["slide"] as? [String: Any])?["durationMs"] as? Int == 443)
    #expect((file["slide"] as? [String: Any])?["note"] as? String == "kept")
    #expect((file["overview"] as? [String: Any])?["highlightSpeed"] as? Int == 3)
    #expect((file["wallpaper"] as? [String: Any])?["parallax"] as? Int == 0)
    #expect(file["mine"] as? Int == 1)
}

@Test func everyStyleSettingSurvivesASave() throws {
    var changes: [String: Any] = [:]
    for style in SwitchStyle.allCases {
        for item in [style.duration] + style.numbers { changes[item.key] = item.range.lowerBound }
        for item in style.choices { changes[item.key] = item.options[1].value }
        changes[style.curveKey] = [0.1, 0.2, 0.3, 0.4]
    }
    let data = try #require(PeekSettings.updated(nil, changes: changes))
    // Everything has a group of its own: nothing is left at the top of the file.
    let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(file.keys.allSatisfy { file[$0] is [String: Any] })
    let settings = PeekSettings(values: PeekSettings.flattened(file))
    for style in SwitchStyle.allCases {
        for item in [style.duration] + style.numbers { #expect(settings[item] == item.range.lowerBound) }
        for item in style.choices { #expect(settings[item] == item.options[1].value) }
        #expect(settings.curve(style.curveKey, fallback: []) == [0.1, 0.2, 0.3, 0.4])
    }
}

@Test func unknownChoicesFallBack() {
    #expect(PeekSettings(values: ["circleOrigin": "moon"])[.circleOrigin] == "edge")
    #expect(PeekSettings(values: ["slideEffect": "moon"]).switchStyle == .slide)
}

@Test func colorsAreReadFromTheirGroup() {
    let light = PeekSettings(values: PeekSettings.flattened(["colors": ["accent": "#0098fd", "background": "E4E5F5"]])).colors
    #expect(light.accent == RGB("#0098FD"))
    #expect(light.isLight)
    let unset = PeekSettings(values: ["accentColor": "blue", "backgroundColor": "#12"]).colors
    #expect(unset.accent == RGB("#0DB7D4"))
    #expect(unset.background == nil && !unset.isLight)
}
