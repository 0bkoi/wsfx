import Testing
@testable import WSCore

@Test func reportsMoveTheWallpaperWhenNothingSlides() {
    var camera = WallpaperCamera()
    let ticket = camera.ticket
    let taken = camera.report(7, ticket: ticket)
    #expect(taken && camera.index == 7)
}

@Test func onlyTheSlideMovesTheWallpaperWhileItRuns() {
    var camera = WallpaperCamera()
    camera.slide(to: 6)
    let during = camera.ticket
    let taken = camera.report(1, ticket: during)
    #expect(!taken && camera.index == 6)
}

/// Quick presses: Rift was asked before a turn and answers after it, or after the slide.
@Test func anAnswerOlderThanASlideIsIgnored() {
    var camera = WallpaperCamera()
    let before = camera.ticket
    camera.slide(to: 6)
    let during = camera.ticket
    camera.slide(to: 1)
    let ended = camera.endSlide()
    let early = camera.report(0, ticket: before)
    let late = camera.report(6, ticket: during)
    #expect(ended && !early && !late && camera.index == 1)
    let now = camera.ticket
    let fresh = camera.report(2, ticket: now)
    #expect(fresh && camera.index == 2)
}

@Test func endingWithoutASlideDoesNothing() {
    var camera = WallpaperCamera()
    let before = camera.ticket
    let ended = camera.endSlide()
    #expect(!ended && camera.ticket == before)
}
