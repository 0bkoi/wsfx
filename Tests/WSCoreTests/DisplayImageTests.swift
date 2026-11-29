import CoreGraphics
import Foundation
import Testing
@testable import WSCore

@Test func displayCopyKeepsSizeAndTransparencyInTheGivenSpace() throws {
    let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let source = try #require(CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // Left half translucent red, right half empty: a window beside its shadow margin.
    source.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5))
    source.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    let copy = displayReady(try #require(source.makeImage()), space: p3)
    #expect(copy.width == 4 && copy.height == 2)
    #expect(copy.colorSpace?.name == CGColorSpace.displayP3)
    let data = try #require(copy.dataProvider?.data as Data?)
    // 32-bit little-endian premultiplied-first is B, G, R, A in memory.
    #expect(abs(Int(data[3]) - 128) <= 1)
    #expect(data[3 * 4 + 3] == 0)
}

@Test func deviceTaggedCapturesKeepTheirNumbers() throws {
    let device = try #require(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                            | CGBitmapInfo.byteOrder32Little.rawValue))
    device.setFillColor(CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1, 0.6, 0, 1])!)
    device.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    let capture = try #require(device.makeImage())
    let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let out = displayReady(capture, space: p3)
    let bytes = try #require(out.dataProvider?.data as Data?)
    #expect([bytes[2], bytes[1], bytes[0]] == [255, 153, 0])
    #expect(out.colorSpace?.name == p3.name)
}
