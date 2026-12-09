import CoreGraphics
import Foundation
import ImageIO

/// Gives the UI small, ready-to-draw images.
protocol PreviewLoading: Sendable {
    /// Downloads an image and shrinks it so its longest side is at most `maxPixelSize`.
    func image(at url: URL, maxPixelSize: Int) async throws -> CGImage

    /// Same, but for a file that is already on disk.
    func image(fromFile file: URL, maxPixelSize: Int) async throws -> CGImage
}

/// An actor (a type that lets only one task touch its data at a time), because
/// several images can be loading at once and they all share one cache.
actor PreviewLoader: PreviewLoading {
    private let http: any HTTPClient
    private let cache = NSCache<NSString, CGImage>()

    init(http: any HTTPClient) {
        self.http = http
        cache.countLimit = 80
    }

    func image(at url: URL, maxPixelSize: Int) async throws -> CGImage {
        let key = "\(maxPixelSize)|\(url.absoluteString)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let (data, response) = try await http.send(URLRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw WallpaperError.server(status: response.statusCode)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = Self.shrink(source, maxPixelSize: maxPixelSize)
        else { throw WallpaperError.notAnImage }

        cache.setObject(image, forKey: key)
        return image
    }

    func image(fromFile file: URL, maxPixelSize: Int) async throws -> CGImage {
        let key = "\(maxPixelSize)|\(file.path)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = Self.shrink(source, maxPixelSize: maxPixelSize)
        else { throw WallpaperError.notAnImage }

        cache.setObject(image, forKey: key)
        return image
    }

    /// Decodes straight to a small size. A 4K picture fully decoded takes about 37 MB of
    /// memory; decoded at preview size it takes about 3 MB.
    private static func shrink(_ source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
