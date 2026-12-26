import Foundation
import AppKit

/// Thread-safe `NSCache` wrapper.
///
/// `NSCache` is documented as thread-safe, but it is not annotated `Sendable`.
/// This box makes that guarantee explicit so the thumbnail cache can be read
/// synchronously from SwiftUI's layout pass without an actor hop.
private final class ThumbnailCacheBox: @unchecked Sendable {
    let cache = NSCache<NSURL, NSImage>()

    init(countLimit: Int, totalCostLimit: Int) {
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimit
    }

    func image(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func store(_ image: NSImage, for url: URL, cost: Int) {
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// Loads and downsamples thumbnails off the main thread, with an in-memory cache.
///
/// The grid can request dozens of images at once while scrolling, so:
/// - requests are deduplicated per URL (one fetch, many waiters),
/// - concurrency is capped, which matters a great deal here: an unbounded burst
///   of image downloads saturates the connection (and any system proxy), which
///   makes the *API* responses come back truncated and fail to decode,
/// - bytes are decoded once and cached as ready-to-draw `NSImage`,
/// - decoding happens off the main thread, never during layout.
actor ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private let cache = ThumbnailCacheBox(countLimit: 400, totalCostLimit: 160 * 1024 * 1024)
    private let client: HTTPClient
    private var inFlight: [URL: Task<NSImage, Error>] = [:]

    /// Cancellation-safe concurrency limiter (see `AsyncGate`).
    private let gate: AsyncGate

    init(client: HTTPClient = HTTPClient(), maxConcurrent: Int = 4) {
        self.client = client
        self.gate = AsyncGate(limit: maxConcurrent)
    }

    /// Returns a decoded image, from cache when possible.
    /// - Parameter maxPixelSize: downsample target in pixels (already scaled for Retina).
    func image(for url: URL, maxPixelSize: Int = 560) async throws -> NSImage {
        if let cached = cache.image(for: url) {
            return cached
        }
        if let existing = inFlight[url] {
            return try await existing.value
        }

        let task = Task<NSImage, Error> { [client] in
            try await self.acquireSlot()
            do {
                let tempURL = try await client.download(url)
                defer { try? FileManager.default.removeItem(at: tempURL) }
                guard let image = Self.downsample(fileAt: tempURL, maxPixelSize: maxPixelSize) else {
                    throw WallpaperError.decoding("图片无法解码")
                }
                self.releaseSlot()
                return image
            } catch {
                self.releaseSlot()
                throw error
            }
        }
        inFlight[url] = task

        defer { inFlight[url] = nil }
        let image = try await task.value
        cache.store(image, for: url, cost: Self.cost(of: image))
        return image
    }

    /// Synchronous cache hit, used to avoid a placeholder flash on re-render.
    nonisolated func cachedImage(for url: URL) -> NSImage? {
        cache.image(for: url)
    }

    func clear() {
        cache.removeAll()
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
    }

    // MARK: - Concurrency gate

    /// Acquires a download slot, throwing on cancellation rather than queueing
    /// forever. `AsyncGate` owns the tricky resume-once logic.
    private func acquireSlot() async throws {
        try await gate.acquire()
    }

    private func releaseSlot() {
        gate.release()
    }

    private static func cost(of image: NSImage) -> Int {
        Int(image.size.width * image.size.height * 4)
    }

    /// Decodes at the display size instead of full resolution. Measured at
    /// ~1 ms per image for 480 px targets, so it is safe to do inline.
    nonisolated static func downsample(fileAt url: URL, maxPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    nonisolated static func downsample(data: Data, maxPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
