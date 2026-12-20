import Testing
@testable import WSCore

private let grid = Grid(cols: 5, rows: 5)

@Test func stepsStayOnTheGrid() {
    #expect(grid.neighbor(of: 7, .left, count: 25) == 6)
    #expect(grid.neighbor(of: 7, .down, count: 25) == 12)
    #expect(grid.neighbor(of: 5, .left, count: 25) == nil)
    #expect(grid.neighbor(of: 9, .right, count: 25) == nil)
    #expect(grid.neighbor(of: 2, .up, count: 25) == nil)
    #expect(grid.neighbor(of: 7, .down, count: 10) == nil)
}

@Test func pressesWhileRiftIsBusyKeepOnlyTheNewestTarget() {
    var queue = SwitchQueue(active: 0)
    _ = queue.press(.right, grid: grid, count: 25)
    #expect(queue.take() == 1)
    _ = queue.press(.right, grid: grid, count: 25)
    let last = queue.press(.right, grid: grid, count: 25)
    #expect(last?.from == 2 && last?.to == 3)
    #expect(queue.take() == nil)
    queue.finish(success: true)
    #expect(queue.take() == 3)
    queue.finish(success: true)
    #expect(queue.take() == nil && queue.active == 3)
}

@Test func pressingBackBeforeSendingAsksRiftNothing() {
    var queue = SwitchQueue(active: 6)
    _ = queue.press(.right, grid: grid, count: 25)
    _ = queue.press(.left, grid: grid, count: 25)
    #expect(queue.take() == nil && queue.head == 6)
}

@Test func pressingBackWhileSendingSwitchesBack() {
    var queue = SwitchQueue(active: 6)
    _ = queue.press(.right, grid: grid, count: 25)
    #expect(queue.take() == 7)
    _ = queue.press(.left, grid: grid, count: 25)
    queue.finish(success: true)
    #expect(queue.take() == 6)
}

@Test func aFailedSwitchDropsWhatFollowed() {
    var queue = SwitchQueue(active: 6)
    _ = queue.press(.right, grid: grid, count: 25)
    _ = queue.take()
    _ = queue.press(.right, grid: grid, count: 25)
    queue.finish(success: false)
    #expect(queue.take() == nil && queue.head == 6)
}

@Test func theEdgeLeavesTheTargetAlone() {
    var queue = SwitchQueue(active: 4)
    #expect(queue.press(.right, grid: grid, count: 25) == nil)
    #expect(queue.head == 4)
}

@Test func aJumpGoesStraightThereHoweverFar() {
    var queue = SwitchQueue(active: 2)
    let jump = queue.jump(to: 21)
    #expect(jump?.from == 2 && jump?.to == 21)
    #expect(queue.jump(to: 21) == nil)
    #expect(queue.take() == 21)
    // A jump during the switch starts from where that one leads.
    #expect(queue.jump(to: 4)?.from == 21)
    queue.finish(success: true)
    #expect(queue.take() == 4)
    queue.finish(success: true)
    #expect(queue.active == 4 && queue.take() == nil)
}

@Test func switchArgumentsAreADirectionOrANumberFromOne() {
    #expect(SwitchTarget(arguments: ["left"]) == .step(.left))
    #expect(SwitchTarget(arguments: ["goto", "13"]) == .workspace(12))
    for bad in [[], ["goto"], ["goto", "0"], ["goto", "x"], ["13"], ["left", "2"]] {
        #expect(SwitchTarget(arguments: bad) == nil)
    }
}

@Test func theSideOfAJumpIsTheLongerWay() {
    let grid = Grid(cols: 5, rows: 5)
    #expect(grid.direction(from: 3, to: 13) == .down)
    #expect(grid.direction(from: 13, to: 17) == .left)
    #expect(grid.direction(from: 0, to: 4) == .right)
    #expect(grid.direction(from: 20, to: 1) == .up)
}
