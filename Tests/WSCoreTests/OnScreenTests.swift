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

@Test func scrollingWorkspaceSkipsScrolledOffColumns() {
    let leftOff = CGRect(x: -799, y: 43, width: 800, height: 985)
    let rightOff = CGRect(x: 1709, y: 43, width: 800, height: 985)
    let partial = CGRect(x: -400, y: 43, width: 800, height: 985)
    let windows = [
        WindowInfo(frame: leftOff, bundleID: nil, windowID: 1),
        WindowInfo(frame: partial, bundleID: nil, windowID: 2),
        WindowInfo(frame: shown, bundleID: nil, windowID: 3),
        WindowInfo(frame: rightOff, bundleID: nil, windowID: 4),
        WindowInfo(frame: shown, bundleID: nil, windowID: 0),
    ]
    let scrolling = Workspace(index: 0, isActive: false, windows: windows, isScrolling: true)
    #expect(onScreenWindows(in: scrolling, on: screen) == [2, 3])
    #expect(onScreenWindows(in: scrolling, on: screen, excluding: 3) == [2])

    let tiled = Workspace(index: 1, isActive: false, windows: windows, isScrolling: false)
    #expect(onScreenWindows(in: tiled, on: screen, excluding: 3) == [1, 2, 4])
}
