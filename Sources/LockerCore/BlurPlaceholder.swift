import Foundation
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO

/// Generate a tiny blur-up placeholder for an image.
/// Returns a base64-encoded data URI of a ~32px JPEG thumbnail.
public func generateBlurPlaceholder(from imageData: Data) -> String? {
    guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }

    let originalWidth = cgImage.width
    let originalHeight = cgImage.height
    guard originalWidth > 0, originalHeight > 0 else { return nil }

    // Target ~32px on the long edge
    let scale = 32.0 / Double(max(originalWidth, originalHeight))
    let thumbWidth = Int(Double(originalWidth) * scale)
    let thumbHeight = Int(Double(originalHeight) * scale)

    guard let context = CGContext(
        data: nil,
        width: thumbWidth,
        height: thumbHeight,
        bitsPerComponent: 8,
        bytesPerRow: thumbWidth * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    context.interpolationQuality = .low
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: thumbWidth, height: thumbHeight))

    guard let thumbnailImage = context.makeImage() else { return nil }

    // Encode as JPEG
    let mutableData = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        mutableData as CFMutableData,
        "public.jpeg" as CFString,
        1,
        nil
    ) else { return nil }

    CGImageDestinationAddImage(destination, thumbnailImage, [
        kCGImageDestinationLossyCompressionQuality: 0.3
    ] as CFDictionary)

    guard CGImageDestinationFinalize(destination) else { return nil }

    let base64 = (mutableData as Data).base64EncodedString()
    return "data:image/jpeg;base64,\(base64)"
}

#else

/// Stub for Linux — blur-up requires an image processing library.
/// Returns nil on platforms without CoreGraphics.
public func generateBlurPlaceholder(from imageData: Data) -> String? {
    return nil
}

#endif
