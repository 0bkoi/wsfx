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
