import Foundation

/// The contract every wallpaper provider implements.
///
/// ## Adding a new wallpaper site
/// 1. Create `Core/Sources/<YourSite>/<YourSite>Source.swift`.
/// 2. Implement this protocol, mapping the site's payload into `Wallpaper`.
/// 3. Register it once in `SourceRegistry.makeDefault()`.
///
/// Nothing in `Features/` needs to change: the sidebar, filters, grid and
/// download flow all work off the normalised models.
protocol WallpaperSource: Sendable {
    /// Stable machine identifier, e.g. `"wallhaven"`. Used in file names and
    /// as part of `Wallpaper.globalID`, so it must not change.
    var id: String { get }
    /// Name shown in the sidebar.
    var displayName: String { get }
    /// Short blurb shown in Settings.
    var summary: String { get }
    /// What filters/sorting this source understands.
    var capabilities: SourceCapabilities { get }

    /// Whether the source has everything it needs to run (e.g. an API key).
    /// Called before a search so the UI can show a setup prompt instead of
    /// a confusing empty grid.
    func isConfigured() async -> Bool

    /// Fetch one page of results.
    func search(_ request: SearchRequest) async throws -> WallpaperPage

    /// Fetch full details for one item (tags, larger preview, etc.).
    func detail(id: String) async throws -> Wallpaper
}

extension WallpaperSource {
    var summary: String { "" }

    func isConfigured() async -> Bool { true }

    /// Sources that cannot do details can fall back to returning the item as-is.
    func detail(id: String) async throws -> Wallpaper {
        throw WallpaperError.unsupported("该来源不支持获取详情")
    }
}

/// Errors surfaced to the user, each with an actionable message.
enum WallpaperError: LocalizedError, Sendable, Equatable {
    case notConfigured(String)
    case unauthorized(String)
    case notFound
    case rateLimited(retryAfter: TimeInterval?)
    case offline
    case timedOut
    case server(status: Int, message: String?)
    case decoding(String)
    case invalidResponse
    /// Transport failure with a user-facing explanation (TLS, proxy, etc.).
    case network(String)
    case unsupported(String)
    case cancelled
    case fileSystem(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let what):
            return "尚未配置：\(what)"
        case .unauthorized(let hint):
            return hint
        case .notFound:
            return "找不到这张壁纸，可能已被删除"
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "请求过于频繁，请 \(Int(retryAfter.rounded())) 秒后重试"
            }
            return "请求过于频繁，请稍后重试"
        case .offline:
            return "网络不可用，请检查网络连接"
        case .timedOut:
            return "请求超时，请重试"
        case .server(let status, let message):
            if let message, !message.isEmpty {
                return "服务器错误（\(status)）：\(message)"
            }
            return "服务器错误（\(status)）"
        case .network(let message):
            return message
        case .decoding:
            return "返回数据格式无法解析"
        case .invalidResponse:
            return "服务器返回了无效响应"
        case .unsupported(let what):
            return what
        case .cancelled:
            return "请求已取消"
        case .fileSystem(let message):
            return "文件操作失败：\(message)"
        }
    }

    /// Whether retrying the same request might succeed.
    var isRetryable: Bool {
        switch self {
        case .offline, .timedOut, .rateLimited, .server, .network, .invalidResponse:
            return true
        case .notConfigured, .unauthorized, .notFound, .decoding,
             .unsupported, .cancelled, .fileSystem:
            return false
        }
    }

    /// Maps a transport-level `URLError` into a user-facing error.
    static func from(urlError: URLError) -> WallpaperError {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .internationalRoamingOff, .callIsActive:
            return .offline
        case .timedOut:
            return .timedOut
        case .cancelled:
            return .cancelled
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            // Common with flaky proxies/VPNs; the raw system text is not useful.
            return .network("安全连接建立失败，请检查网络或代理设置后重试")
        case .badServerResponse, .cannotParseResponse:
            return .invalidResponse
        case .cannotLoadFromNetwork, .resourceUnavailable:
            return .network("网络资源暂时不可用，请稍后重试")
        default:
            return .network("网络请求失败，请稍后重试")
        }
    }
}
