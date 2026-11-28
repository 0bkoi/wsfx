import CoreGraphics

/// The body of a shadowed window capture, in pixels measured from the upper-left corner.
/// An uncertain position asks the capture caller to try again without shadows.
public func capturedWindowBody(in image: CGImage, width: Int, height: Int, shadowSpace: Int) -> CGRect? {
    let stride = image.bytesPerRow
    guard width > 0, height > 0, shadowSpace >= 0, width <= image.width, height <= image.height,
          image.bitsPerPixel == 32, image.bitsPerComponent == 8, image.width <= stride / 4,
          let data = image.dataProvider?.data else { return nil }

    // A provider may include scanline padding. Check the last addressable pixel,
    // including all its channels, before reading from the borrowed byte pointer.
    let rowBytes = image.width * 4
    let length = CFDataGetLength(data)
    guard length >= rowBytes, image.height - 1 <= (length - rowBytes) / stride,
          let bytes = CFDataGetBytePtr(data) else { return nil }

    let first: Bool
    switch image.alphaInfo {
    case .premultipliedFirst, .first: first = true
    case .premultipliedLast, .last: first = false
    default: return nil
    }
    let little = image.bitmapInfo.contains(.byteOrder32Little)
    let alphaIndex = little == first ? 3 : 0

    return withExtendedLifetime(data) {
        func alpha(_ x: Int, _ y: Int) -> Int {
            Int(bytes[y * stride + x * 4 + alphaIndex])
        }

        // The body produces abrupt steps on both edges even if it is translucent,
        // whereas a drop shadow fades gradually. Equal candidates are ambiguous.
        func origin(bodySize: Int, imageSize: Int, profile: (Int) -> Int) -> Int? {
            let limit = min(shadowSpace, imageSize - bodySize)
            func sample(_ position: Int) -> Int {
                (0..<imageSize).contains(position) ? profile(position) : 0
            }
            var best: Int?
            var bestScore = 23
            for position in 0...limit {
                let start = sample(position) - sample(position - 1)
                let end = sample(position + bodySize - 1) - sample(position + bodySize)
                let score = min(start, end)
                if score > bestScore {
                    bestScore = score
                    best = position
                } else if score == bestScore {
                    best = nil
                }
            }
            return best
        }

        let rows = [height * 3 / 8, height / 2, height * 5 / 8]
        guard let left = origin(bodySize: width, imageSize: image.width, profile: { x in
            rows.reduce(0) { $0 + alpha(x, $1) }
        }) else { return nil }
        let columns = [left + width * 3 / 8, left + width / 2, left + width * 5 / 8]
        guard let top = origin(bodySize: height, imageSize: image.height, profile: { y in
            columns.reduce(0) { $0 + alpha($1, y) }
        }) else { return nil }
        return CGRect(x: left, y: top, width: width, height: height)
    }
}
