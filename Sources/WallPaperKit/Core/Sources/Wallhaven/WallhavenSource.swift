import Foundation

/// Wallhaven (https://wallhaven.cc) adapter.
///
/// Only public endpoints are used. NSFW results require the user's own API key,
/// which is stored in the user's config file and never bundled with the app.
struct WallhavenSource: WallpaperSource {
    /// Stable identifier, also used as the config-file key for the API key.
    static let identifier = "wallhaven"

    let id = WallhavenSource.identifier
    let displayName = "Wallhaven"
    let summary = "海量高质量壁纸，支持分类、纯净度、比例与颜色筛选。成人内容需要填写你自己的 API Key。"
    let capabilities: SourceCapabilities = .all

    private let client: HTTPClient
    private let apiKeyProvider: @Sendable () -> String?
    private let queryBuilder = WallhavenQueryBuilder()

    init(
        client: HTTPClient = HTTPClient(),
        apiKeyProvider: @escaping @Sendable () -> String? = {
            ConfigFile.shared.apiKey(for: WallhavenSource.identifier)
        }
    ) {
        self.client = client
        self.apiKeyProvider = apiKeyProvider
    }

    func isConfigured() async -> Bool { true }

    func search(_ request: SearchRequest) async throws -> WallpaperPage {
        // An all-zero bitmask means "no categories/purities"; the API would
        // return an empty set, so short-circuit with a clear empty page.
        if queryBuilder.isEmptySelection(request) {
            return .empty(page: request.page)
        }

        let url = queryBuilder.url(for: request, apiKey: apiKeyProvider())
        let decoded = try await Self.decodeSearch(url: url, client: client)

        let items = decoded.data.compactMap { $0.toWallpaper(sourceID: id) }
        return WallpaperPage(
            items: items,
            page: decoded.meta.currentPage,
            lastPage: max(decoded.meta.currentPage, decoded.meta.lastPage),
            totalCount: decoded.meta.total,
            nextCursor: nil
        )
    }

    /// Decodes the search payload, retrying once on a malformed body.
    ///
    /// Field types are handled leniently in the DTOs, but a genuinely truncated
    /// response still needs a retry; doing it here turns a confusing
    /// "无法解析" error into a successful load.
    private static func decodeSearch(url: URL, client: HTTPClient) async throws -> WallhavenSearchResponse {
        var lastError: Error?
        for attempt in 1...2 {
            let data = try await client.data(for: url)
            do {
                return try JSONDecoder().decode(WallhavenSearchResponse.self, from: data)
            } catch {
                lastError = error
                if attempt < 2 {
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
        }
        throw WallpaperError.decoding(lastError?.localizedDescription ?? "返回数据格式无法解析")
    }

    func detail(id wallpaperID: String) async throws -> Wallpaper {
        let trimmed = wallpaperID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw WallpaperError.notFound }

        var components = URLComponents(string: "https://wallhaven.cc/api/v1/w/\(trimmed)")!
        if let key = apiKeyProvider(), !key.isEmpty {
            components.queryItems = [.init(name: "apikey", value: key)]
        }

        let data = try await client.data(for: components.url!)
        let decoded: WallhavenDetailResponse
        do {
            decoded = try JSONDecoder().decode(WallhavenDetailResponse.self, from: data)
        } catch {
            throw WallpaperError.decoding(error.localizedDescription)
        }

        guard let wallpaper = decoded.data.toWallpaper(sourceID: id) else {
            throw WallpaperError.decoding("详情数据缺少必要字段")
        }
        return wallpaper
    }
}
