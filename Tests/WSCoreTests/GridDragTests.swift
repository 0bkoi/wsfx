import CoreGraphics
import Testing
@testable import WSCore

@Test func aDragLandsOnTheNearestCellInsideTheGrid() throws {
    let grid = Grid(cols: 5, rows: 5)
    func at(_ delta: String, _ n: Int = 25) throws -> (x: Double, y: Double, target: Int) {
        try #require(GridDrag("10 move " + delta)?.position(from: 12, grid: grid, count: n))
    }
    #expect(try at("1.75 -1.1").x == 3.75)
    #expect(try at("1.75 -1.1").target == 9)
    #expect(try at("-2.5 4.8").target == 20)
    #expect(try at("10 0").target == 14)
    #expect(try at("-0.49 0.49").target == 12)
    #expect(try at("2 1", 17).target == 16)
}

@Test func malformedDragMessagesAreRejected() {
    #expect(GridDrag("42 end nan 1") == nil)
    #expect(GridDrag("42 press 1 1") == nil)
    #expect(GridDrag("42 end 1") == nil)
}

@Test func theDesktopCatchesUpWithFingersThatMovedFirst() {
    var camera = DragCamera(origin: CGPoint(x: 2, y: 1), follow: 1)
    camera.fingers = CGPoint(x: 3, y: 1)
    camera.pickUp(from: CGPoint(x: 2, y: 1), at: 10)
    #expect(camera.position(at: 10) == CGPoint(x: 2, y: 1))
    #expect(abs(camera.position(at: 10 + DragCamera.catchUp / 2).x - 2.5) < 1e-9)
    camera.fingers = CGPoint(x: 4, y: 0)
    #expect(camera.position(at: 11) == CGPoint(x: 4, y: 0))
}

@Test func theDesktopCanMerelyLeanTowardsTheFingers() {
    var camera = DragCamera(origin: CGPoint(x: 2, y: 2), follow: 0.1)
    camera.fingers = CGPoint(x: 4, y: 1)
    #expect(camera.position(at: 1) == CGPoint(x: 2.2, y: 1.9))
}

@Test func theCameraOverAPointShowsThatPoint() {
    let geometry = SlideGeometry(grid: Grid(cols: 5, rows: 5), pageSize: CGSize(width: 1000, height: 500), spacing: 100)
    let camera = geometry.camera(at: CGPoint(x: 2, y: 3))
    #expect(camera == geometry.camera(17))
    #expect(geometry.visible(between: camera, camera) == [17])
    let between = geometry.camera(at: CGPoint(x: 1.5, y: 0.5))
    #expect(geometry.visible(between: between, between) == [1, 2, 6, 7])
}

@Test func aStrokeStepsOnceItIsLongAndStraightEnough() {
    func step(_ delta: String) -> Direction? { GridDrag("1 move " + delta)?.step }
    #expect(step("0.6 0.1") == .right)
    #expect(step("-0.6 0.1") == .left)
    #expect(step("0.1 0.6") == .down)
    #expect(step("0.1 -0.6") == .up)
    #expect(step("0.49 0") == nil)
    #expect(step("0.6 0.6") == nil)
}
