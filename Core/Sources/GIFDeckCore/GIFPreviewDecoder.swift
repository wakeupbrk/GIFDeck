import Foundation
import ImageIO

/// CGImage is immutable; decoded preview frames can safely cross the actor boundary.
public struct GIFPreviewFrame: @unchecked Sendable {
    public let image: CGImage
    public let delay: Double
    public let nextIndex: Int
    public let isAnimated: Bool
}

/// Decode a single small frame at a time rather than retaining an entire GIF.
public actor GIFPreviewDecoder {
    private var source: CGImageSource?
    private let url: URL
    private let maxPixels: Int

    public init(url: URL, maxPixels: Int = 180) {
        self.url = url
        self.maxPixels = maxPixels
    }

    public func frame(at requestedIndex: Int) -> GIFPreviewFrame? {
        if source == nil {
            source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        }
        guard let source, CGImageSourceGetCount(source) > 0 else { return nil }
        let count = CGImageSourceGetCount(source)
        let index = requestedIndex % count
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
        return GIFPreviewFrame(image: image, delay: max(0.04, min(delay, 10)), nextIndex: (index + 1) % count,
            isAnimated: count > 1 && gif != nil)
    }
}
