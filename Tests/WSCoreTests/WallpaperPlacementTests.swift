import CoreGraphics
import Testing
@testable import WSCore

private let placement = WallpaperPlacement(grid: Grid(cols: 5, rows: 5), screenSize: CGSize(width: 1000, height: 600), scale: 1.5)

@Test func cornerCellsShowCornersOfTheImage() {
    // Bottom-left coordinates: the top-left cell has the image pushed fully down.
    #expect(placement.position(of: 0) == CGPoint(x: 0, y: -300))
    #expect(placement.position(of: 24) == CGPoint(x: -500, y: 0))
}

@Test func betweenCellsIsBetweenPositions() {
    #expect(placement.position(column: 0.5, row: 0) == CGPoint(x: -62.5, y: -300))
}

@Test func overshootingTheGridStopsAtTheImageEdge() {
    #expect(placement.position(column: -0.2, row: -0.2) == placement.position(of: 0))
    #expect(placement.position(column: 4.2, row: 4.2) == placement.position(of: 24))
}
