import Foundation

/// Holds every available wallpaper source.
///
/// Registration order is the order shown in the sidebar. Adding a source is a
/// one-line change in `makeDefault()` plus the new adapter file.
final class SourceRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var sources: [WallpaperSource] = []

    static let shared = SourceRegistry.makeDefault()

    init(sources: [WallpaperSource] = []) {
        self.sources = sources
    }

    /// The production source list. **Add new wallpaper sites here.**
    static func makeDefault() -> SourceRegistry {
        SourceRegistry(sources: [
            WallhavenSource(),
            // Add further sources below, e.g.:
            // UnsplashSource(apiKeyProvider: { ConfigFile.shared.apiKey(for: "unsplash") }),
        ])
    }

    func register(_ source: WallpaperSource) {
        lock.lock()
        defer { lock.unlock() }
        sources.removeAll { $0.id == source.id }
        sources.append(source)
    }

    var all: [WallpaperSource] {
        lock.lock()
        defer { lock.unlock() }
        return sources
    }

    func source(id: String) -> WallpaperSource? {
        all.first { $0.id == id }
    }

    var isEmpty: Bool { all.isEmpty }
}
