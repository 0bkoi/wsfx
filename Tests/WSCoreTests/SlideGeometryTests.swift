import CoreGraphics
import Testing
@testable import WSCore

private let geometry = SlideGeometry(grid: Grid(cols: 5, rows: 5), pageSize: CGSize(width: 1000, height: 600), spacing: 100)

@Test func theCameraBringsItsPageToTheOrigin() {
    for index in [0, 4, 7, 24] {
        let page = geometry.page(index), camera = geometry.camera(index)
        #expect(page.x + camera.x == 0 && page.y + camera.y == 0)
        #expect(geometry.gridPoint(camera) == CGPoint(x: index % 5, y: index / 5))
    }
}

@Test func rowsGoDownTheScreen() {
    #expect(geometry.page(5) == CGPoint(x: 0, y: -700))
    #expect(geometry.page(1) == CGPoint(x: 1100, y: 0))
}

@Test func aMoveSeesThePagesItPasses() {
    #expect(geometry.visible(between: geometry.camera(0), geometry.camera(2)) == [0, 1, 2])
    #expect(geometry.visible(between: geometry.camera(7), geometry.camera(7)) == [7])
    // Half way down from 0, heading for 1: all four corners can be on screen.
    #expect(geometry.visible(between: CGPoint(x: 0, y: 350), geometry.camera(1)) == [0, 1, 5, 6])
}

@Test func overshootPastTheGridSeesTheEdgePages() {
    #expect(geometry.visible(between: CGPoint(x: 300, y: 0), geometry.camera(0)) == [0])
    #expect(geometry.visible(between: CGPoint(x: -9000, y: 0), CGPoint(x: -9000, y: 0)) == [4])
}
