import XCTest
@testable import WSCore

final class GridDragTests: XCTestCase {
    func testPositions() throws {
        let grid = Grid(cols: 5, rows: 5)
        func at(_ delta: String, _ n: Int = 25) throws -> (x: Double, y: Double, target: Int) {
            try XCTUnwrap(GridDrag("10 move " + delta)?.position(from: 12, grid: grid, count: n))
        }
        XCTAssertEqual(try at("1.75 -1.1").x, 3.75)
        XCTAssertEqual(try at("1.75 -1.1").target, 9)
        XCTAssertEqual(try at("-2.5 4.8").target, 20)
        XCTAssertEqual(try at("10 0").target, 14)
        XCTAssertEqual(try at("-0.49 0.49").target, 12)
        XCTAssertEqual(try at("2 1", 17).target, 16)
        XCTAssertNil(GridDrag("42 end nan 1"))
        XCTAssertNil(GridDrag("42 press 1 1"))
        XCTAssertNil(GridDrag("42 end 1"))
    }
    func testSingleJump() {
        var queue = SwitchQueue(active: 2)
        queue.select(21)
        XCTAssertEqual(queue.take(), 21)
        queue.finish(success: true)
        XCTAssertEqual(queue.active, 21)
        XCTAssertNil(queue.take())
    }
}
