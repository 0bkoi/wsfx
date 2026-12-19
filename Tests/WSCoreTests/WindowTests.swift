import CoreGraphics
import Foundation
import Testing
@testable import WSCore

@Test func windowSmallerThanItsTileIsNotStretched() {
    // A QuickTime player in a tiled column.
    let tile = CGRect(x: 858, y: 43, width: 417, height: 985)
    let rect = windowRect(tile: tile, captured: CGSize(width: 416, height: 269))
    #expect(rect == CGRect(x: 858, y: 43, width: 416, height: 269))
}

@Test func windowWithoutACaptureUsesItsTile() {
    let tile = CGRect(x: 10, y: 43, width: 841, height: 985)
    #expect(windowRect(tile: tile, captured: nil) == tile)
}

private func image(alpha: CGFloat, covering part: CGRect? = nil) -> CGImage {
    let size = CGRect(x: 0, y: 0, width: 160, height: 120)
    let ctx = CGContext(data: nil, width: 160, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: alpha))
    ctx.fill(part ?? size)
    return ctx.makeImage()!
}

@Test func fullyTransparentCaptureIsBlank() {
    #expect(isBlank(image(alpha: 0)))
}

@Test func darkOrTranslucentWindowsAreNotBlank() {
    #expect(!isBlank(image(alpha: 1)))
    #expect(!isBlank(image(alpha: 0.2)))
    #expect(!isBlank(image(alpha: 1, covering: CGRect(x: 0, y: 0, width: 80, height: 120))))
}

private func captureImage(width: Int, height: Int, littleEndian: Bool = true,
                          alpha: (Int, Int) -> UInt8) -> CGImage {
    let stride = width * 4 + 12
    var pixels = Data(repeating: 0, count: stride * height)
    let alphaIndex = littleEndian ? 3 : 0
    for y in 0..<height {
        for x in 0..<width {
            pixels[y * stride + x * 4 + alphaIndex] = alpha(x, y)
        }
    }
    let byteOrder: CGBitmapInfo = littleEndian ? .byteOrder32Little : .byteOrder32Big
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
                   space: CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: byteOrder.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)),
                   provider: CGDataProvider(data: pixels as CFData)!, decode: nil, shouldInterpolate: false,
                   intent: .defaultIntent)!
}

@Test(arguments: [true, false]) func findsTranslucentWindowWithinAsymmetricShadow(littleEndian: Bool) {
    let body = CGRect(x: 9, y: 5, width: 40, height: 32)
    let image = captureImage(width: 68, height: 55, littleEndian: littleEndian) { x, y in
        if body.contains(CGPoint(x: x, y: y)) { return 120 }
        let dx = max(0, 9 - x, x - 48)
        let dy = max(0, 5 - y, y - 36)
        return UInt8(max(0, 30 - 5 * dx - 3 * dy))
    }
    #expect(capturedWindowBody(in: image, width: 40, height: 32, shadowSpace: 30) == body)
    #expect(capturedWindowBody(in: image, width: 40, height: 32, shadowSpace: 8) == nil)
}

@Test func blankOrAmbiguousWindowDoesNotGetAnEstimatedBody() {
    let blank = captureImage(width: 68, height: 55) { _, _ in 0 }
    #expect(capturedWindowBody(in: blank, width: 40, height: 32, shadowSpace: 30) == nil)
    let ambiguous = captureImage(width: 40, height: 20) { x, y in
        (3..<15).contains(y) && ((4..<12).contains(x) || (19..<27).contains(x)) ? 120 : 0
    }
    #expect(capturedWindowBody(in: ambiguous, width: 8, height: 12, shadowSpace: 30) == nil)
}

@Test func scrollingPreviewCropsBothEdgesAndSkipsParkedColumns() {
    let screen = CGSize(width: 1000, height: 800)
    let frame = CGRect(x: -300, y: 0, width: 600, height: 800)
    let left = scrollingPreview(frame, display: screen)
    #expect(left?.frame == CGRect(x: 0, y: 0, width: 300, height: 800))
    #expect(left?.contents == CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    let right = scrollingPreview(frame.offsetBy(dx: 1000, dy: 0), display: screen)
    #expect(right?.contents == CGRect(x: 0, y: 0, width: 0.5, height: 1))
    #expect(scrollingPreview(frame.offsetBy(dx: 1299, dy: 0), display: screen) == nil)
    #expect(scrollingPreview(frame.offsetBy(dx: -299, dy: 0), display: screen) == nil)
}

@Test func viewportCountsParkedColumnsOnceAndTracksPartialEdges() {
    func column(_ index: Int?, _ x: CGFloat, _ width: CGFloat = 500) -> WindowInfo {
        WindowInfo(frame: CGRect(x: x, y: 0, width: width, height: 400),
                   bundleID: nil, windowID: 0, column: index)
    }
    func bar(_ windows: [WindowInfo]) -> ClosedRange<CGFloat>? {
        scrollingViewport(windows, display: CGSize(width: 1000, height: 800))
    }
    #expect(bar([column(0, 0), column(1, 500)]) == nil)
    #expect(bar([column(0, 0), column(1, 500), column(2, 999), column(3, 999)]) == 0...0.5)
    #expect(bar([column(0, -499), column(1, -499), column(2, 0), column(3, 500)]) == 0.5...1)
    #expect(bar([column(2, 750), column(0, -250), column(1, 250), column(1, 250),
                 column(3, 999), column(nil, 0)]) == 0.125...0.625)
    #expect(bar([column(0, -500, 1000), column(1, 500)]) == (1.0 / 3.0)...1)
}
