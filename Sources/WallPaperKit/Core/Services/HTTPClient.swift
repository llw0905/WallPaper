import Foundation

/// Thin async HTTP layer shared by all sources.
///
/// Responsibilities:
/// - Sets a descriptive `User-Agent` (required by Wallhaven).
/// - Maps status codes into `WallpaperError` with actionable messages.
/// - Tracks rate-limit headers so the UI can back off instead of hammering.
///
/// It deliberately does **not** implement any proxying: `URLSession` already
/// honours the macOS system proxy settings, and the app must not ship its own
/// network interception.
actor HTTPClient {
    private let session: URLSession
    private let userAgent: String

    /// Last observed rate-limit state, used to throttle requests proactively.
    private var remainingQuota: Int?
    private var quotaResetDate: Date?

    init(userAgent: String = "WallPaper/1.0 (macOS)") {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        // Keep a small in-memory cache for thumbnails/JSON; the disk cache is
        // handled separately by ThumbnailLoader.
        config.requestCachePolicy = .useProtocolCachePolicy
        // Bounding the per-host connection count keeps a burst of image
        // downloads from starving API calls. Combined with the concurrency gate
        // in ThumbnailLoader, this is what prevents truncated JSON responses.
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)
        self.userAgent = userAgent
    }

    /// Remaining requests in the current window, when the server reports it.
    var quotaRemaining: Int? { remainingQuota }

    /// Fetches and decodes JSON, mapping every failure mode to `WallpaperError`.
    ///
    /// Wallhaven is flaky in two specific ways that are handled here rather than
    /// being surfaced to the user:
    /// - it serves an HTML page (sometimes with a 2xx status) when rate limited
    ///   or behind an overloaded upstream;
    /// - it intermittently returns 502/503 HTML error pages.
    /// Both are retried a bounded number of times with backoff.
    func data(for url: URL, apiKey: String? = nil) async throws -> Data {
        var attempt = 0
        while true {
            attempt += 1
            do {
                return try await performOnce(url: url, apiKey: apiKey)
            } catch let error as WallpaperError {
                guard attempt < Self.maxAttempts, Self.shouldRetry(error), let delay = Self.backoffDelay(attempt: attempt) else {
                    throw error
                }
                try? await Task.sleep(for: delay)
            }
        }
    }

    /// Total attempts, including the first one.
    static let maxAttempts = 3

    /// Which failures are worth another try.
    static func shouldRetry(_ error: WallpaperError) -> Bool {
        switch error {
        case .offline, .timedOut, .rateLimited, .invalidResponse, .network:
            return true
        case .server(let status, _):
            // Negative codes are URLError values (TLS hiccups, bad responses)
            // which are usually transient on a flaky connection or proxy.
            return status >= 500 || status < 0
        case .notConfigured, .unauthorized, .notFound, .decoding,
             .unsupported, .cancelled, .fileSystem:
            return false
        }
    }

    private func performOnce(url: URL, apiKey: String?) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            // Wallhaven accepts the key as a query param; we also send the
            // documented header form for forward compatibility.
            request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }

        let body: Data
        let response: URLResponse
        do {
            (body, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw WallpaperError.from(urlError: error)
        } catch {
            throw WallpaperError.server(status: -1, message: error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw WallpaperError.invalidResponse
        }

        recordQuota(from: http)

        switch http.statusCode {
        case 200...299:
            // A success code alone does not guarantee JSON.
            guard Self.isJSONResponse(http, body: body) else {
                if Self.looksLikeRateLimitPage(body) {
                    throw WallpaperError.rateLimited(retryAfter: nil)
                }
                throw WallpaperError.server(status: http.statusCode, message: "服务器返回了网页而不是数据")
            }
            return body

        case 401:
            throw WallpaperError.unauthorized("API Key 无效或缺失，请在设置中检查")
        case 403:
            throw WallpaperError.unauthorized("没有权限访问该内容，可能需要 API Key")
        case 404:
            throw WallpaperError.notFound
        case 429:
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            throw WallpaperError.rateLimited(retryAfter: retryAfter)
        default:
            throw WallpaperError.server(status: http.statusCode, message: Self.errorMessage(from: body))
        }
    }

    // MARK: - Response inspection

    /// True when the payload can actually be parsed as JSON.
    static func isJSONResponse(_ response: HTTPURLResponse, body: Data) -> Bool {
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("json") { return true }
        // Some responses omit or misreport the header; fall back to sniffing.
        let head = String(decoding: body.prefix(64), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return head.hasPrefix("{") || head.hasPrefix("[")
    }

    /// Detects the HTML "Too many requests" page Wallhaven returns when throttled.
    static func looksLikeRateLimitPage(_ data: Data) -> Bool {
        guard let text = String(data: data.prefix(4096), encoding: .utf8) else { return false }
        let lowered = text.lowercased()
        return lowered.contains("too many request")
            || lowered.contains("rate limit")
            || lowered.contains("429")
    }

    /// Extracts an error message from either the JSON envelope or an HTML page.
    static func errorMessage(from data: Data) -> String? {
        if let decoded = try? JSONDecoder().decode(WallhavenErrorResponse.self, from: data) {
            return decoded.error
        }
        if let text = String(data: data.prefix(2048), encoding: .utf8),
           text.lowercased().contains("<html") {
            // Avoid dumping markup into the UI.
            if let range = text.range(of: "<title>"),
               let end = text.range(of: "</title>") {
                let title = text[range.upperBound..<end.lowerBound]
                return title.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return "服务器返回了网页而不是数据"
        }
        return nil
    }

    /// Delay before an automatic retry, or nil when the wait would be too long.
    static func backoffDelay(attempt: Int, retryAfter: TimeInterval? = nil) -> Duration? {
        if let retryAfter, retryAfter > 0 {
            // Do not stall the UI for long windows; surface the error instead.
            guard retryAfter <= 5 else { return nil }
            return .milliseconds(Int(retryAfter * 1000))
        }
        return .milliseconds(600 * attempt)
    }

    /// Downloads a large binary to a temporary file without buffering it in memory.
    func download(_ url: URL, onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        // With a progress callback the download runs as a delegate-based task so
        // byte counts can be reported; otherwise the simpler async API is used.
        if let onProgress {
            return try await downloadReportingProgress(request, onProgress: onProgress)
        }

        do {
            let (tempURL, response) = try await session.download(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw WallpaperError.invalidResponse
            }
            switch http.statusCode {
            case 200...299:
                return tempURL
            case 404:
                throw WallpaperError.notFound
            case 429:
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                throw WallpaperError.rateLimited(retryAfter: retryAfter)
            default:
                throw WallpaperError.server(status: http.statusCode, message: nil)
            }
        } catch let error as URLError {
            throw WallpaperError.from(urlError: error)
        } catch let error as WallpaperError {
            throw error
        } catch {
            throw WallpaperError.server(status: -1, message: error.localizedDescription)
        }
    }

    /// Streams a download to disk while reporting progress.
    private func downloadReportingProgress(
        _ request: URLRequest,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let delegate = ProgressDelegate(onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (tempURL, response) = try await session.download(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw WallpaperError.invalidResponse
            }
            switch http.statusCode {
            case 200...299:
                onProgress(1)
                return tempURL
            case 404:
                throw WallpaperError.notFound
            case 429:
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                throw WallpaperError.rateLimited(retryAfter: retryAfter)
            default:
                throw WallpaperError.server(status: http.statusCode, message: nil)
            }
        } catch let error as URLError {
            throw WallpaperError.from(urlError: error)
        } catch let error as WallpaperError {
            throw error
        } catch {
            throw WallpaperError.server(status: -1, message: error.localizedDescription)
        }
    }

    /// Bridges `URLSession` byte counts into a progress callback.
    private final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let onProgress: @Sendable (Double) -> Void

        init(onProgress: @escaping @Sendable (Double) -> Void) {
            self.onProgress = onProgress
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            guard totalBytesExpectedToWrite > 0 else { return }
            let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            onProgress(min(max(fraction, 0), 1))
        }
    }

    private func recordQuota(from response: HTTPURLResponse) {
        if let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init) {
            remainingQuota = remaining
        }
        if let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init) {
            quotaResetDate = Date(timeIntervalSince1970: reset)
        }
    }
}
