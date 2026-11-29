import CoreGraphics
import Testing
@testable import WSCore

@Test func aBorderIsTheSameSizeLargerOnEverySide() {
    let window = CGRect(x: 10, y: 43, width: 842, height: 982)
    let around = (id: UInt32(2), frame: window.insetBy(dx: -13, dy: -13))
    let other = (id: UInt32(1), frame: CGRect(x: 846, y: 30, width: 867, height: 1008))
    let found = borderWindow(around: window, among: [other, around])
    #expect(found?.id == 2 && found?.outset == 13)
    #expect(borderWindow(around: window, among: [other]) == nil)
    // The same middle but a wider window is not it, nor is the window itself.
    #expect(borderWindow(around: window, among: [(3, window.insetBy(dx: -13, dy: 20)), (4, window)]) == nil)
}
