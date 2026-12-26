import Foundation
import AppKit
import UniformTypeIdentifiers

/// Downloads wallpapers to disk and applies them to the desktop.
actor WallpaperManager {
    private let client: HTTPClient
    private let fileManager: FileManager

    init(client: HTTPClient = HTTPClient(), fileManager: FileManager = .default) {
        self.client = client
        self.fileManager = fileManager
    }

    /// Cache for images that are set as wallpaper but not explicitly downloaded,
    /// so repeated "set wallpaper" taps do not re-download a 10 MB file.
    private var cachedPaths: [String: URL] = [:]

    private var cacheDirectory: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("WallPaper", isDirectory: true)
            .appendingPathComponent("Cache", isDirectory: true)
    }

    // MARK: - Download

    /// Downloads a wallpaper into `directory`, returning the final file URL.
    ///
    /// Existing files are never overwritten: a `-1`, `-2`, … suffix is added so
    /// the user does not silently lose a previously downloaded image.
    func download(
        _ wallpaper: Wallpaper,
        to directory: URL,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        try ensureDirectory(directory)

        let destination = uniqueDestination(
            in: directory,
            baseName: wallpaper.downloadBaseName,
            extension: wallpaper.fileExtension
        )

        let tempURL = try await client.download(wallpaper.fullURL)
        progress?(1.0)

        do {
            try fileManager.moveItem(at: tempURL, to: destination)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw WallpaperError.fileSystem(error.localizedDescription)
        }

        // Validate the payload is a real image; a truncated or HTML error page
        // would otherwise be saved and then fail at "set wallpaper" time.
        guard let source = CGImageSourceCreateWithURL(destination as CFURL, nil),
              CGImageSourceGetCount(source) > 0
        else {
            try? fileManager.removeItem(at: destination)
            throw WallpaperError.fileSystem("下载的文件不是有效图片")
        }

        return destination
    }

    // MARK: - Set as wallpaper

    /// Ensures a decodable image file exists on disk for this wallpaper.
    ///
    /// Split out from the desktop application step so that `NSScreen` (which is
    /// main-actor bound and not `Sendable`) never crosses an isolation boundary.
    func prepareImage(for wallpaper: Wallpaper, existingFile: URL? = nil) async throws -> URL {
        let imageURL: URL
        if let existingFile, fileManager.fileExists(atPath: existingFile.path) {
            imageURL = existingFile
        } else {
            imageURL = try await cachedImage(for: wallpaper)
        }

        // Verify decodability before touching the desktop.
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              CGImageSourceGetCount(source) > 0
        else {
            throw WallpaperError.fileSystem("图片无法解码，未设置壁纸")
        }
        return imageURL
    }

    /// Returns a cached copy of the image, downloading it once.
    private func cachedImage(for wallpaper: Wallpaper) async throws -> URL {
        let key = wallpaper.globalID
        if let cached = cachedPaths[key], fileManager.fileExists(atPath: cached.path) {
            return cached
        }

        try ensureDirectory(cacheDirectory)
        let destination = cacheDirectory
            .appendingPathComponent(wallpaper.downloadBaseName)
            .appendingPathExtension(wallpaper.fileExtension)

        if fileManager.fileExists(atPath: destination.path) {
            cachedPaths[key] = destination
            return destination
        }

        let tempURL = try await client.download(wallpaper.fullURL)
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try? fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: tempURL, to: destination)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw WallpaperError.fileSystem(error.localizedDescription)
        }

        cachedPaths[key] = destination
        return destination
    }

    /// Clears the "set wallpaper" cache.
    func clearCache() {
        cachedPaths.removeAll()
        try? fileManager.removeItem(at: cacheDirectory)
    }

    /// Total size of the cache directory in bytes.
    func cacheSize() -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: - Helpers

    private func ensureDirectory(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        if !fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            do {
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            } catch {
                throw WallpaperError.fileSystem(error.localizedDescription)
            }
        } else if !isDirectory.boolValue {
            throw WallpaperError.fileSystem("\(url.lastPathComponent) 不是文件夹")
        }
    }

    /// Produces a non-colliding destination such as `wallhaven-abc-1.jpg`.
    ///
    /// Uses `FileManager.default` rather than the stored instance so the method
    /// stays `nonisolated` and callable from tests without an actor hop.
    nonisolated func uniqueDestination(in directory: URL, baseName: String, extension ext: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension(ext)
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(baseName)-\(counter)")
                .appendingPathExtension(ext)
            counter += 1
            if counter > 9999 { break }
        }
        return candidate
    }
}
