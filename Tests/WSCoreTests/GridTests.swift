import CoreGraphics
import Testing
@testable import WSCore

@Test func cornersMapToTheEndsOfTheWallpaper() {
    let grid = Grid(cols: 5, rows: 5)
    #expect(grid.fraction(of: 0) == (0, 0))
    #expect(grid.fraction(of: 4) == (1, 0))
    #expect(grid.fraction(of: 24) == (1, 1))
    #expect(grid.fraction(of: 12) == (0.5, 0.5))
}

@Test func singleRowStaysCentredAndIndexIsClamped() {
    let grid = Grid(cols: 3, rows: 1)
    #expect(grid.fraction(of: 0).y == 0.5)
    #expect(grid.fraction(of: 99) == (1, 0.5))
    #expect(grid.fraction(of: -1) == (0, 0.5))
}

@Test func laterCellsMoveTheImageUpAndLeft() {
    let origin = Grid(cols: 5, rows: 5).imageOrigin(of: 24, screen: CGSize(width: 1000, height: 600), scale: 1.5)
    #expect(origin == CGPoint(x: -500, y: -300))
}
