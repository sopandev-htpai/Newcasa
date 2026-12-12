import Foundation
import AppKit
import ImageIO
import AVFoundation

/// Asynchronously generates and caches photo thumbnails.
actor ThumbnailService {

    static let shared = ThumbnailService()

    private let cache = NSCache<NSURL, NSImage>()
    private var inProgress: [URL: Task<NSImage?, Never>] = [:]

    private init() {
        cache.countLimit = 600
        cache.totalCostLimit = 200 * 1024 * 1024   // 200 MB
    }

    /// Returns a thumbnail, loading from cache or generating on demand.
    func thumbnail(for url: URL, size: CGFloat = 200) async -> NSImage? {
        let nsURL = url as NSURL

        // Cache hit
        if let cached = cache.object(forKey: nsURL) { return cached }

        // Coalesce duplicate requests for the same URL
        if let existing = inProgress[url] {
            return await existing.value
        }

        let task = Task<NSImage?, Never> {
            let img = await Self.generate(url: url, size: size)
            if let img {
                let cost = Int(size * size * 4)
                self.cache.setObject(img, forKey: url as NSURL, cost: cost)
            }
            self.inProgress.removeValue(forKey: url)
            return img
        }
        inProgress[url] = task
        return await task.value
    }

    func invalidate(url: URL) {
        cache.removeObject(forKey: url as NSURL)
    }

    // MARK: - Private generation

    private static func generate(url: URL, size: CGFloat) async -> NSImage? {
        if kSupportedVideoExtensions.contains(url.pathExtension.lowercased()) {
            return await generateVideoThumbnail(url: url, size: size)
        }
        return await Task.detached(priority: .utility) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(size * 2)  // 2× for Retina
            ]
            guard
                let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
            else { return nil }

            // .zero keeps the CGImage's natural size — forcing a square here
            // would report a wrong aspect ratio and stretch the thumbnail
            return NSImage(cgImage: cgImg, size: .zero)
        }.value
    }

    /// Grabs a frame near the start of a video for the grid thumbnail.
    private static func generateVideoThumbnail(url: URL, size: CGFloat) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size * 2, height: size * 2)

        let duration = (try? await asset.load(.duration).seconds) ?? 0
        // 10% in (capped at 1s) avoids black lead-in frames
        let time = CMTime(seconds: min(1.0, max(0, duration * 0.1)), preferredTimescale: 600)
        guard let cg = try? await generator.image(at: time).image else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
}
