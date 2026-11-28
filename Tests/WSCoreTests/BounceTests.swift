import Testing
@testable import WSCore

@Test func leavingOrArrivingOnceIsExpected() {
    var detector = BounceDetector()
    let departing = [true, false].map { detector.observe(1, visible: $0) }
    let arriving = [false, true].map { detector.observe(2, visible: $0) }
    #expect(departing + arriving == [false, false, false, false])
}

@Test func aParkedWindowComingBackIsABounce() {
    // Seen with iTerm: parked, restored for 36 ms, parked again.
    var detector = BounceDetector()
    let flagged = [true, false, true, false].map { detector.observe(1, visible: $0) }
    #expect(flagged == [false, false, true, true])
}
