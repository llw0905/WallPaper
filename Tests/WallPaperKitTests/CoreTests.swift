import Testing
import Foundation
@testable import WallPaperKit

// MARK: - File naming

@Suite("File naming")
struct FileNamingTests {
    @Test("download base name combines source and id")
    func baseName() {
        let wallpaper = makeWallpaper(id: "abc123", sourceID: "wallhaven")
        #expect(wallpaper.downloadBaseName == "wallhaven-abc123")
    }

    @Test("path separators and reserved characters are stripped")
    func sanitises() {
        #expect("a/b".sanitisedFileName == "a-b")
        #expect("a:b".sanitisedFileName == "a-b")
        #expect("a\\b".sanitisedFileName == "a-b")
        #expect("a*b?c".sanitisedFileName == "a-b-c")
        #expect("a\nb".sanitisedFileName == "a-b")
        #expect("a|b".sanitisedFileName == "a-b")
        #expect("a<b>c".sanitisedFileName == "a-b-c")
    }

    @Test("empty and dot names fall back to a safe default")
    func fallback() {
        #expect("".sanitisedFileName == "wallpaper")
        #expect(".".sanitisedFileName == "wallpaper")
        #expect("..".sanitisedFileName == "wallpaper")
        #expect("   ".sanitisedFileName == "wallpaper")
    }

    @Test("very long names are truncated")
    func truncation() {
        let long = String(repeating: "a", count: 300)
        #expect(long.sanitisedFileName.count == 120)
    }

    @Test("extension is derived from the MIME type")
    func extensionFromMIME() {
        #expect(makeWallpaper(mime: "image/jpeg").fileExtension == "jpg")
        #expect(makeWallpaper(mime: "image/png").fileExtension == "png")
        #expect(makeWallpaper(mime: "image/webp").fileExtension == "webp")
        #expect(makeWallpaper(mime: "IMAGE/JPEG").fileExtension == "jpg", "MIME match is case-insensitive")
    }

    @Test("extension falls back to the URL path")
    func extensionFromURL() {
        let wallpaper = makeWallpaper(mime: nil, path: "https://example.com/img/photo.png")
        #expect(wallpaper.fileExtension == "png")
    }

    @Test("unknown formats default to jpg")
    func extensionFallback() {
        let wallpaper = makeWallpaper(mime: "application/octet-stream", path: "https://example.com/file")
        #expect(wallpaper.fileExtension == "jpg")
    }
}

// MARK: - Orientation

@Suite("Orientation and aspect")
struct OrientationTests {
    @Test("orientation buckets")
    func buckets() {
        #expect(makeWallpaper(width: 1920, height: 1080).orientation == .landscape)
        #expect(makeWallpaper(width: 1080, height: 1920).orientation == .portrait)
        #expect(makeWallpaper(width: 1000, height: 1000).orientation == .square)
        // Near-square values fall into the square bucket on purpose.
        #expect(makeWallpaper(width: 1000, height: 1100).orientation == .square)
    }

    @Test("aspect ratio is width over height")
    func aspect() {
        let wallpaper = makeWallpaper(width: 2560, height: 1440)
        #expect(abs(wallpaper.aspectRatio - 1.7778) < 0.001)
    }

    @Test("zero height does not divide by zero")
    func zeroHeight() {
        #expect(makeWallpaper(width: 100, height: 0).aspectRatio == 1)
    }
}

// MARK: - Registry

@Suite("Source registry")
struct SourceRegistryTests {
    @Test("default registry exposes Wallhaven")
    func defaultRegistry() {
        let registry = SourceRegistry.makeDefault()
        #expect(!registry.all.isEmpty)
        #expect(registry.source(id: "wallhaven") != nil)
        #expect(registry.source(id: "wallhaven")?.displayName == "Wallhaven")
    }

    @Test("unknown ids return nil")
    func unknownSource() {
        #expect(SourceRegistry.makeDefault().source(id: "nope") == nil)
    }

    @Test("registering the same id replaces instead of duplicating")
    func deduplicatesByID() {
        let registry = SourceRegistry()
        registry.register(StubSource(id: "a", displayName: "First"))
        registry.register(StubSource(id: "a", displayName: "Second"))
        #expect(registry.all.count == 1)
        #expect(registry.source(id: "a")?.displayName == "Second")
    }

    @Test("registration order is preserved")
    func preservesOrder() {
        let registry = SourceRegistry()
        registry.register(StubSource(id: "x", displayName: "X"))
        registry.register(StubSource(id: "y", displayName: "Y"))
        #expect(registry.all.map(\.id) == ["x", "y"])
    }
}

// MARK: - Pagination

@Suite("Pagination model")
struct PaginationTests {
    @Test("hasMore reflects the last page")
    func hasMore() {
        let page = WallpaperPage(items: [], page: 1, lastPage: 3, totalCount: 50, nextCursor: nil)
        #expect(page.hasMore)

        let last = WallpaperPage(items: [], page: 3, lastPage: 3, totalCount: 50, nextCursor: nil)
        #expect(!last.hasMore)
    }

    @Test("a cursor always means more results")
    func cursorImpliesMore() {
        let page = WallpaperPage(items: [], page: 1, lastPage: 1, totalCount: nil, nextCursor: "abc")
        #expect(page.hasMore)
    }

    @Test("page copy helper only changes the page")
    func pageCopy() {
        var request = SearchRequest()
        request.keywords = "forest"
        let next = request.page(4)
        #expect(next.page == 4)
        #expect(next.keywords == "forest")
        #expect(request.page == 1, "the original request must not mutate")
    }

    @Test("empty page reports no more results")
    func emptyPage() {
        #expect(!WallpaperPage.empty().hasMore)
        #expect(WallpaperPage.empty().totalCount == 0)
    }
}

// MARK: - Download destination

@Suite("Download destinations")
struct DownloadDestinationTests {
    @Test("first download uses the plain name")
    func firstFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manager = WallpaperManager()
        let url = manager.uniqueDestination(in: directory, baseName: "wallhaven-abc", extension: "jpg")
        #expect(url.lastPathComponent == "wallhaven-abc.jpg")
    }

    @Test("existing files are never overwritten")
    func avoidsCollisions() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manager = WallpaperManager()
        let first = manager.uniqueDestination(in: directory, baseName: "shot", extension: "png")
        try Data("x".utf8).write(to: first)

        let second = manager.uniqueDestination(in: directory, baseName: "shot", extension: "png")
        #expect(second.lastPathComponent == "shot-1.png")

        try Data("y".utf8).write(to: second)
        let third = manager.uniqueDestination(in: directory, baseName: "shot", extension: "png")
        #expect(third.lastPathComponent == "shot-2.png")
    }
}

// MARK: - Errors

@Suite("Error mapping")
struct ErrorTests {
    @Test("retryable errors are identified")
    func retryable() {
        #expect(WallpaperError.offline.isRetryable)
        #expect(WallpaperError.timedOut.isRetryable)
        #expect(WallpaperError.rateLimited(retryAfter: 5).isRetryable)
        #expect(WallpaperError.server(status: 500, message: nil).isRetryable)

        #expect(!WallpaperError.notFound.isRetryable)
        #expect(!WallpaperError.unauthorized("x").isRetryable)
        #expect(!WallpaperError.cancelled.isRetryable)
    }

    @Test("messages are user-facing, not raw codes")
    func messages() {
        #expect(WallpaperError.offline.errorDescription?.contains("网络") == true)
        #expect(WallpaperError.notFound.errorDescription?.contains("找不到") == true)
        #expect(WallpaperError.rateLimited(retryAfter: 30).errorDescription?.contains("30") == true)
        #expect(WallpaperError.rateLimited(retryAfter: nil).errorDescription?.contains("稍后") == true)
    }

    @Test("URL errors map to actionable cases")
    func urlErrorMapping() {
        let offline = WallpaperError.from(
            urlError: URLError(.notConnectedToInternet)
        )
        #expect(offline == .offline)

        let timeout = WallpaperError.from(urlError: URLError(.timedOut))
        #expect(timeout == .timedOut)

        let cancelled = WallpaperError.from(urlError: URLError(.cancelled))
        #expect(cancelled == .cancelled)
    }
}

// MARK: - Settings

@Suite("Settings persistence")
struct SettingsTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "wp-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test("download directory round-trips")
    func downloadDirectory() {
        let defaults = freshDefaults()
        let store = SettingsStore(defaults: defaults)
        let custom = URL(fileURLWithPath: "/tmp/wp-custom", isDirectory: true)
        store.downloadDirectory = custom

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.downloadDirectory.path == custom.path)
    }

    @Test("defaults are sensible on first launch")
    func firstLaunchDefaults() {
        let store = SettingsStore(defaults: freshDefaults())
        #expect(store.scaling == .fill)
        #expect(store.multiScreenBehaviour == .allScreens)
        #expect(store.defaultPurities == [.sfw])
        #expect(store.defaultSorting == .topList)
        #expect(store.autoSetAfterDownload == false)
    }

    @Test("enum preferences round-trip")
    func enumPreferences() {
        let defaults = freshDefaults()
        let store = SettingsStore(defaults: defaults)
        store.scaling = .stretch
        store.multiScreenBehaviour = .mainScreen
        store.defaultSorting = .random

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.scaling == .stretch)
        #expect(reloaded.multiScreenBehaviour == .mainScreen)
        #expect(reloaded.defaultSorting == .random)
    }

    @Test("missing download directory is created")
    func createsDirectory() throws {
        let store = SettingsStore(defaults: freshDefaults())
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-ensure-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        store.downloadDirectory = directory
        let created = try store.ensureDownloadDirectory()
        #expect(FileManager.default.fileExists(atPath: created.path))
    }

    @Test("a file in place of a directory is rejected")
    func rejectsFile() throws {
        let store = SettingsStore(defaults: freshDefaults())
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-file-\(UUID().uuidString)")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        store.downloadDirectory = file
        #expect(throws: WallpaperError.self) {
            try store.ensureDownloadDirectory()
        }
    }
}

// MARK: - Helpers

private func makeWallpaper(
    id: String = "abc123",
    sourceID: String = "wallhaven",
    width: Int = 1920,
    height: Int = 1080,
    mime: String? = "image/jpeg",
    path: String = "https://example.com/img.jpg"
) -> Wallpaper {
    Wallpaper(
        id: id,
        sourceID: sourceID,
        thumbnailURL: URL(string: "https://example.com/thumb.jpg")!,
        previewURL: URL(string: "https://example.com/preview.jpg")!,
        fullURL: URL(string: path)!,
        width: width,
        height: height,
        fileSize: 1024,
        mimeType: mime,
        colors: ["#000000"],
        category: "general",
        purity: "sfw",
        views: 1,
        favorites: 1,
        pageURL: URL(string: "https://example.com/w/\(id)"),
        createdAt: nil
    )
}

/// Minimal source used to test registry behaviour without networking.
private struct StubSource: WallpaperSource {
    let id: String
    let displayName: String
    let capabilities: SourceCapabilities = [.keywords]

    func search(_ request: SearchRequest) async throws -> WallpaperPage {
        .empty(page: request.page)
    }
}

// MARK: - Network error messages

@Suite("Network error mapping")
struct NetworkErrorMappingTests {
    @Test("connectivity failures map to offline")
    func offlineCases() {
        #expect(WallpaperError.from(urlError: URLError(.cannotFindHost)) == .offline)
        #expect(WallpaperError.from(urlError: URLError(.cannotConnectToHost)) == .offline)
        #expect(WallpaperError.from(urlError: URLError(.networkConnectionLost)) == .offline)
    }

    @Test("TLS failures get a readable Chinese message")
    func tlsMessages() {
        let error = WallpaperError.from(urlError: URLError(.secureConnectionFailed))
        let message = error.errorDescription ?? ""
        #expect(!message.isEmpty)
        #expect(!message.contains("TLS error"), "raw system text must not reach the UI")
        #expect(message.contains("安全连接"))
        #expect(!message.contains("服务器错误"), "transport failures should not be labelled as server errors")
        #expect(error.isRetryable, "TLS hiccups are usually transient")
    }

    @Test("bad responses map to invalidResponse")
    func badResponse() {
        #expect(WallpaperError.from(urlError: URLError(.badServerResponse)) == .invalidResponse)
        #expect(WallpaperError.from(urlError: URLError(.cannotParseResponse)) == .invalidResponse)
    }

    @Test("no message exposes a bare numeric code")
    func noRawCodes() {
        let cases: [URLError.Code] = [
            .secureConnectionFailed, .cannotLoadFromNetwork,
            .resourceUnavailable, .unknown,
        ]
        for code in cases {
            let message = WallpaperError.from(urlError: URLError(code)).errorDescription ?? ""
            #expect(!message.contains("(-"), "message should not leak codes: \(message)")
        }
    }
}
