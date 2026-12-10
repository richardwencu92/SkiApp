import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum LodgingScreenshotPhoto {
    // Booking screens usually place the property image in a wide band. Reject bands
    // that contain recognized text or lack photo-like color and texture.
    static func extract(from image: CGImage, textBoxes: [CGRect]) -> Data? {
        guard !textBoxes.isEmpty else { return nil }
        let width = 96
        let height = max(1, image.height * width / image.width)
        guard let context = bitmap(width: width, height: height), let data = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        let left = width / 12
        let right = width - left
        let minimumHeight = width / 3
        let scanStart = height / 18
        let scanEnd = height - height / 12
        var best = 0..<0
        var start: Int?

        for y in scanStart...scanEnd {
            let row = 1 - (CGFloat(y) + 0.5) / CGFloat(height)
            let hasText = textBoxes.contains { row >= $0.minY - 0.009 && row <= $0.maxY + 0.009 }
            var textured = 0
            var colored = 0
            if !hasText && y < scanEnd {
                for x in left..<right {
                    let i = (y * width + x) * 4
                    let j = i + 4
                    let r = Int(pixels[i])
                    let g = Int(pixels[i + 1])
                    let b = Int(pixels[i + 2])
                    if abs(r - Int(pixels[j])) + abs(g - Int(pixels[j + 1])) + abs(b - Int(pixels[j + 2])) > 22 {
                        textured += 1
                    }
                    if max(r, g, b) - min(r, g, b) > 14 { colored += 1 }
                }
            }
            if textured * 3 >= right - left && colored * 4 >= right - left {
                if start == nil { start = y }
            } else if let first = start {
                if y - first > best.count { best = first..<y }
                start = nil
            }
        }

        guard best.count >= minimumHeight, best.count <= width * 2 else { return nil }
        let scale = CGFloat(image.width) / CGFloat(width)
        let yScale = CGFloat(image.height) / CGFloat(height)
        let crop = CGRect(x: CGFloat(left) * scale, y: CGFloat(best.lowerBound + 2) * yScale,
                          width: CGFloat(right - left) * scale, height: CGFloat(best.count - 4) * yScale)
        guard let photo = image.cropping(to: crop.integral) else { return nil }
        return jpeg(photo)
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    private static func jpeg(_ photo: CGImage) -> Data? {
        let scale = min(1, 480.0 / CGFloat(max(photo.width, photo.height)))
        let width = max(1, Int(CGFloat(photo.width) * scale))
        let height = max(1, Int(CGFloat(photo.height) * scale))
        guard let context = bitmap(width: width, height: height) else { return nil }
        context.interpolationQuality = .high
        context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let resized = context.makeImage() else { return nil }

        for quality in [0.7, 0.5, 0.34] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, resized, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), data.length <= 48_000 { return data as Data }
        }
        return nil
    }
}
