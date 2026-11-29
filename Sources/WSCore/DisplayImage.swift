import CoreGraphics

/// A copy of `image` in the display's colour space and native pixel layout. Core
/// Animation otherwise converts captures itself, on the main thread during commit,
/// which stalls a switch for hundreds of milliseconds. Call this off the main thread.
///
/// ScreenCaptureKit tags window captures as device RGB: their numbers are already the
/// display's, and converting them as if they were not washes the colours out.
public func displayReady(_ image: CGImage, space: CGColorSpace = CGDisplayCopyColorSpace(CGMainDisplayID())) -> CGImage {
    guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue) else { return image }
    context.setBlendMode(.copy)
    let isDevice = image.colorSpace?.name == CGColorSpaceCreateDeviceRGB().name
        || image.colorSpace == CGColorSpaceCreateDeviceRGB()
    let image = isDevice ? image.copy(colorSpace: space) ?? image : image
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context.makeImage() ?? image
}
