import Foundation
import Testing
@testable import WSCore

// Three presses: the second arrives while Rift works on the first and is replaced by the third.
private let log = """
11-28 20:00:00.040 press #1 right waited 40ms
11-28 20:00:00.045 window slide started from cache
11-28 20:00:00.100 press #2 right waited 10ms
11-28 20:00:00.101 window slide retarget -> 3
11-28 20:00:00.120 press #3 right waited 12ms
11-28 20:00:00.121 window slide retarget -> 4
11-28 20:00:00.170 rift -> 2 for #1 ready after 60ms, took 70ms
11-28 20:00:00.240 rift -> 4 for #3 queued after 0ms, took 70ms
11-28 20:00:00.250 window slide confirmed +129ms
11-28 20:00:00.900 window slide handoff after 20ms windows NOT in place
11-28 20:00:05.000 MARK something
11-28 20:00:09.000 press #4 up waited 15ms
11-28 20:00:09.607 window slide started from cache
"""

@Test func timelineCountsFromTheKeyPress() {
    let first = SwitchTimeline.parse(log)[0]
    #expect(first.queued == 40 && first.riftStart == 100 && first.riftEnd == 170)
    #expect(first.target == 2 && first.motion == 45 && first.start == .cache && !first.merged)
}

@Test func aReplacedPressIsMarkedMerged() {
    let items = SwitchTimeline.parse(log)
    #expect(items[1].merged && items[1].riftStart == nil && items[1].start == .turn)
    #expect(!items[2].merged && items[2].target == 4)
}

@Test func theEndBelongsToTheLastPress() {
    let third = SwitchTimeline.parse(log)[2]
    #expect(third.confirmed == 142 && third.handoff == 792)
    #expect(third.problem == "NOT in place")
}

@Test func aVeryLateStartIsStillShown() {
    let late = SwitchTimeline.parse(log)[3]
    #expect(late.motion == 622 && late.direction == "up" && !late.merged)
}

@Test func savingSettingsKeepsOtherKeys() throws {
    let data = Data(#"{"speed": 3, "windowSlideMs": 360}"#.utf8)
    let saved = try #require(PeekSettings.updated(data, changes: ["windowSlideMs": 700]))
    let values = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
    #expect((values["overview"] as? [String: Any])?["highlightSpeed"] as? Int == 3)
    #expect((values["slide"] as? [String: Any])?["durationMs"] as? Int == 700)
}

@Test func brokenSettingsFileIsNotOverwritten() {
    #expect(PeekSettings.updated(Data("{ \"speed\": ".utf8), changes: ["speed": 1]) == nil)
}


@Test func timelineTellsAnOldStartFromAFreshCache() {
    let items = SwitchTimeline.parse("""
    11-28 10:00:00.000 press #1 right waited 10ms
    11-28 10:00:00.015 window slide started from cache, old 12s
    11-28 10:00:00.130 window slide fresh source +115ms 1/1
    11-28 10:00:05.000 press #2 left waited 10ms
    11-28 10:00:05.012 window slide started from cache
    """)
    #expect(items.map(\.start) == [.old, .cache])
    #expect(items[0].motion == 25)
}
