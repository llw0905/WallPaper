import Foundation
import AppKit

/// Loads **full-resolution** wallpaper images for the window-filling preview.
///
/// This is deliberately separate from `ThumbnailLoader`:
/// - it fetches `fullURL` (the original upload), not a thumbnail;
/// - it still decodes at the *display* size rather than the native pixel size,
///   because a 5599×3149 JPEG would otherwise cost ~70 MB of backing store per
///   image for no visible benefit on a 3024×1964 display;
/// - downloads are streamed to disk and decoded via `CGImageSource`, so the
///   multi-megabyte payload never has to sit in memory as raw bytes.
actor FullImageLoader {
    static let shared = FullImageLoader()

    /// A decoded image plus the pixel size it was decoded at.
    struct Loaded: Sendable {
        let image: NSImage
        let pixelWidth: Int
        let pixelHeight: Int
    }

    /// Cache key includes the decode target, so a smaller request for the same
    /// wallpaper cannot poison the cache with a low-resolution image.
    private struct CacheKey: Hashable {
        let url: URL
        let maxPixelSize: Int
    }

    private final class CacheBox: @unchecked Sendable {
        let cache = NSCache<NSString, NSImage>()

        init(countLimit: Int, totalCostLimit: Int) {
            cache.countLimit = countLimit
            cache.totalCostLimit = totalCostLimit
        }

        func image(for key: CacheKey) -> NSImage? {
            cache.object(forKey: Self.nsKey(key))
        }

        func store(_ image: NSImage, for key: CacheKey) {
            cache.setObject(image, forKey: Self.nsKey(key), cost: Self.cost(image))
        }

        func removeAll() {
            cache.removeAllObjects()
        }

        private static func nsKey(_ key: CacheKey) -> NSString {
            "\(key.url.absoluteString)#\(key.maxPixelSize)" as NSString
        }

        private static func cost(_ image: NSImage) -> Int {
            Int(image.size.width * image.size.height * 4)
        }
    }

    private let cache = CacheBox(countLimit: 12, totalCostLimit: 320 * 1024 * 1024)
    private let client: HTTPClient
    private var inFlight: [CacheKey: Task<Loaded, Error>] = [:]

    init(client: HTTPClient = HTTPClient()) {
        self.client = client
    }

    /// Synchronous cache hit so re-opening the preview does not flash a spinner.
    nonisolated func cachedImage(for url: URL, maxPixelSize: Int) -> NSImage? {
        cache.image(for: CacheKey(url: url, maxPixelSize: maxPixelSize))
    }

    /// Downloads and decodes the original image.
    ///
    /// - Parameters:
    ///   - maxPixelSize: longest edge to decode at. Pass the display's pixel
    ///     size (points × backing scale) to avoid decoding far beyond what can
    ///     be shown.
    ///   - onProgress: called with download progress in 0...1 when the server
    ///     reports a content length.
    func image(
        for url: URL,
        maxPixelSize: Int,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Loaded {
        let key = CacheKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = cache.image(for: key) {
            return Loaded(
                image: cached,
                pixelWidth: Int(cached.size.width),
                pixelHeight: Int(cached.size.height)
            )
        }
        if let existing = inFlight[key] {
            return try await existing.value
        }

        let task = Task<Loaded, Error> { [client] in
            let tempURL = try await client.download(url, onProgress: onProgress)
            defer { try? FileManager.default.removeItem(at: tempURL) }

            guard let loaded = Self.decode(fileAt: tempURL, maxPixelSize: maxPixelSize) else {
                throw WallpaperError.decoding("原图无法解码")
            }
            return loaded
        }
        inFlight[key] = task

        do {
            let loaded = try await task.value
            inFlight[key] = nil
            cache.store(loaded.image, for: key)
            return loaded
        } catch {
            // Remove the failed task so a retry starts a fresh download instead
            // of awaiting an already-failed task forever.
            inFlight[key] = nil
            throw error
        }
    }

    /// Warms the cache for images likely to be shown next.
    ///
    /// Originals can be several megabytes, so switching with ← / → would
    /// otherwise stall on every keypress. Neighbours are fetched quietly; any
    /// failure is ignored because nothing is displaying them yet.
    func prefetch(urls: [URL], maxPixelSize: Int) {
        for url in urls {
            Task.detached(priority: .utility) { [weak self] in
                guard let self else { return }
                if await self.cachedImageExists(url: url, maxPixelSize: maxPixelSize) { return }
                _ = try? await self.image(for: url, maxPixelSize: maxPixelSize)
            }
        }
    }

    private func cachedImageExists(url: URL, maxPixelSize: Int) -> Bool {
        let key = CacheKey(url: url, maxPixelSize: maxPixelSize)
        return cache.image(for: key) != nil || inFlight[key] != nil
    }

    func clear() {
        cache.removeAll()
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
    }

    /// Decodes a file at the given longest-edge target, preserving orientation.
    nonisolated static func decode(fileAt url: URL, maxPixelSize: Int) -> Loaded? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let image = NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
        return Loaded(image: image, pixelWidth: cgImage.width, pixelHeight: cgImage.height)
    }
}

extension FullImageLoader {
    /// Decode target for a window of the given size, in backing pixels.
    ///
    /// Clamped to a sane range: never below 800 px (a small window still
    /// deserves a sharp image) and never above 4096 px (beyond that the decode
    /// cost is not visible on any built-in display).
    nonisolated static func decodeTarget(forViewSize size: CGSize, scale: CGFloat) -> Int {
        let longest = max(size.width, size.height) * max(scale, 1)
        return min(max(Int(longest.rounded()), 800), 4096)
    }
}
