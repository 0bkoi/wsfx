import CoreGraphics
import Testing
@testable import WSCore

private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
private let shown = CGRect(x: 10, y: 43, width: 1690, height: 985)
private let parked = CGRect(x: 1709, y: 1010, width: 1690, height: 985)

@Test func finishedSwitchIsInPlace() {
    #expect(windowsInPlace(arriving: [shown], departing: [parked], screen: screen))
    #expect(windowsInPlace(arriving: [], departing: [], screen: screen))
}

@Test func arrivingWindowStillParkedIsNotInPlace() {
    // iTerm moved about 100 ms after the overlay had already gone.
    #expect(!windowsInPlace(arriving: [parked], departing: [parked], screen: screen))
}

@Test func departingWindowStillShowingIsNotInPlace() {
    #expect(!windowsInPlace(arriving: [shown], departing: [shown], screen: screen))
}
