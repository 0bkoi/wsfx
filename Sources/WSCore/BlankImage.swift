import CoreGraphics

/// Every sample on an 8×8 grid is fully transparent: WindowServer now and then hands
/// back such a capture for a window it is moving back on screen.
public func isBlank(_ image: CGImage) -> Bool {
    var pixels = [UInt8](repeating: 0, count: 8 * 8)
    return pixels.withUnsafeMutableBytes { buffer in
        guard let ctx = CGContext(data: buffer.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        return buffer.allSatisfy { $0 == 0 }
    }
}

