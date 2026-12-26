import Testing
import Foundation
@testable import WallPaperKit

// MARK: - Fixtures

/// Loads a JSON fixture captured from the real Wallhaven API.
private func fixtureData(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(
        forResource: name.replacingOccurrences(of: ".json", with: ""),
        withExtension: "json",
        subdirectory: "Fixtures"
    ) else {
        // `.copy("Fixtures")` keeps the directory, so also try the flat path.
        if let flat = Bundle.module.url(forResource: name, withExtension: nil) {
            return try Data(contentsOf: flat)
        }
        throw FixtureError.missing(name)
    }
    return try Data(contentsOf: url)
}

private enum FixtureError: Error { case missing(String) }

// MARK: - Decoding

@Suite("Wallhaven decoding")
struct WallhavenDecodingTests {
    @Test("search response decodes real payload")
    func decodesSearch() throws {
        let data = try fixtureData("search_nature.json")
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: data)

        #expect(!response.data.isEmpty)
        #expect(response.meta.currentPage == 1)
        #expect(response.meta.lastPage >= 1)
        #expect(response.meta.perPage == 24)
    }

    @Test("search items map into domain wallpapers")
    func mapsToDomain() throws {
        let data = try fixtureData("search_nature.json")
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: data)

        let wallpapers = response.data.compactMap { $0.toWallpaper(sourceID: "wallhaven") }
        #expect(wallpapers.count == response.data.count, "every row should map")

        let first = try #require(wallpapers.first)
        #expect(first.sourceID == "wallhaven")
        #expect(first.width > 0)
        #expect(first.height > 0)
        #expect(first.thumbnailURL.scheme == "https")
        #expect(first.fullURL.scheme == "https")
        #expect(first.pageURL != nil)
        #expect(first.globalID == "wallhaven:\(first.id)")
        #expect(first.resolutionLabel == "\(first.width)×\(first.height)")
    }

    @Test("detail response decodes")
    func decodesDetail() throws {
        let data = try fixtureData("detail.json")
        let response = try JSONDecoder().decode(WallhavenDetailResponse.self, from: data)

        #expect(response.data.id == "21j38m")
        let wallpaper = try #require(response.data.toWallpaper(sourceID: "wallhaven"))
        #expect(wallpaper.width == 5599)
        #expect(wallpaper.height == 3149)
        #expect(wallpaper.mimeType == "image/jpeg")
        #expect(wallpaper.fileExtension == "jpg")
        #expect(!wallpaper.colors.isEmpty)
        #expect(wallpaper.orientation == .landscape)
    }

    @Test("empty result decodes to an empty page")
    func decodesEmpty() throws {
        let data = try fixtureData("search_empty.json")
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: data)

        #expect(response.data.isEmpty)
        #expect(response.meta.total == 0)
        #expect(response.meta.currentPage == 1)
    }

    @Test("error envelopes decode")
    func decodesErrors() throws {
        let unauthorized = try JSONDecoder().decode(
            WallhavenErrorResponse.self,
            from: try fixtureData("error_401.json")
        )
        #expect(unauthorized.error == "Unauthorized")

        let notFound = try JSONDecoder().decode(
            WallhavenErrorResponse.self,
            from: try fixtureData("error_404.json")
        )
        #expect(notFound.error == "Nothing here")
    }

    @Test("created_at parses as UTC")
    func parsesDate() {
        let date = WallhavenWallpaper.parseDate("2026-11-15 11:14:52")
        let unwrapped = try? #require(date)
        #expect(unwrapped != nil)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: unwrapped!)
        #expect(parts.year == 2026)
        #expect(parts.month == 11)
        #expect(parts.day == 15)
        #expect(parts.hour == 11)
    }

    @Test("invalid dates are ignored rather than throwing")
    func ignoresBadDate() {
        #expect(WallhavenWallpaper.parseDate(nil) == nil)
        #expect(WallhavenWallpaper.parseDate("") == nil)
        #expect(WallhavenWallpaper.parseDate("not a date") == nil)
    }
}

// MARK: - Query building

@Suite("Wallhaven query building")
struct WallhavenQueryTests {
    let builder = WallhavenQueryBuilder()

    private func queryItems(_ request: SearchRequest, apiKey: String? = nil) -> [String: String] {
        let url = builder.url(for: request, apiKey: apiKey)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var result: [String: String] = [:]
        for item in components.queryItems ?? [] {
            result[item.name] = item.value ?? ""
        }
        return result
    }

    @Test("categories are encoded as a bitmask")
    func categoryBitmask() {
        var request = SearchRequest()
        request.categories = [.general]
        #expect(queryItems(request)["categories"] == "100")

        request.categories = [.anime]
        #expect(queryItems(request)["categories"] == "010")

        request.categories = [.people]
        #expect(queryItems(request)["categories"] == "001")

        request.categories = [.general, .anime, .people]
        #expect(queryItems(request)["categories"] == "111")

        request.categories = [.general, .people]
        #expect(queryItems(request)["categories"] == "101")
    }

    @Test("purity is encoded as a bitmask")
    func purityBitmask() {
        var request = SearchRequest()
        request.purities = [.sfw]
        #expect(queryItems(request)["purity"] == "100")

        request.purities = [.sketchy]
        #expect(queryItems(request)["purity"] == "010")

        request.purities = [.nsfw]
        #expect(queryItems(request)["purity"] == "001")

        request.purities = [.sfw, .sketchy, .nsfw]
        #expect(queryItems(request)["purity"] == "111")
    }

    @Test("keywords are trimmed and percent-encoded")
    func keywordEncoding() {
        var request = SearchRequest()
        request.keywords = "  nature sky  "
        let url = builder.url(for: request, apiKey: nil)
        #expect(url.absoluteString.contains("q=nature%20sky"))

        request.keywords = "   "
        #expect(queryItems(request)["q"] == nil, "blank keywords must be omitted")
    }

    @Test("topRange is only sent for toplist sorting")
    func topRangeOnlyForTopList() {
        var request = SearchRequest()
        request.sorting = .topList
        request.topRange = .oneWeek
        #expect(queryItems(request)["topRange"] == "1w")

        request.sorting = .dateAdded
        #expect(queryItems(request)["topRange"] == nil)
    }

    @Test("page is clamped to a safe range")
    func pageClamping() {
        var request = SearchRequest()
        request.page = 0
        #expect(queryItems(request)["page"] == "1", "page=0 makes the API return HTTP 500")

        request.page = -5
        #expect(queryItems(request)["page"] == "1")

        request.page = 99_999
        #expect(queryItems(request)["page"] == "1000")

        request.page = 7
        #expect(queryItems(request)["page"] == "7")
    }

    @Test("relevance sorting is dropped without keywords")
    func relevanceRequiresKeywords() {
        var request = SearchRequest()
        request.sorting = .relevance
        request.keywords = ""
        #expect(queryItems(request)["sorting"] == "date_added")

        request.keywords = "forest"
        #expect(queryItems(request)["sorting"] == "relevance")
    }

    @Test("unknown sorting falls back instead of trusting the server")
    func sortingWhitelist() {
        #expect(WallhavenQueryBuilder.validSorting.contains("toplist"))
        #expect(!WallhavenQueryBuilder.validSorting.contains("bogus"))
    }

    @Test("ratios are comma-joined in a stable order")
    func ratioEncoding() {
        var request = SearchRequest()
        request.ratios = [.widescreen16x9, .landscape]
        // Order follows the enum, not the Set, so URLs are deterministic.
        #expect(queryItems(request)["ratios"] == "landscape,16x9")
    }

    @Test("color filter is normalised and validated")
    func colorEncoding() {
        var request = SearchRequest()
        request.color = "#AABBCC"
        #expect(queryItems(request)["colors"] == "aabbcc")

        request.color = "aabbcc"
        #expect(queryItems(request)["colors"] == "aabbcc")

        request.color = "#GGGGGG"
        #expect(queryItems(request)["colors"] == nil, "invalid hex must be dropped")

        request.color = "#abc"
        #expect(queryItems(request)["colors"] == nil)
    }

    @Test("minimum resolution maps to atleast")
    func resolutionEncoding() {
        var request = SearchRequest()
        request.minimumResolution = .uhd4K
        #expect(queryItems(request)["atleast"] == "3840x2160")

        request.minimumResolution = .quadHD
        #expect(queryItems(request)["atleast"] == "2560x1440")
    }

    @Test("api key is only included when present")
    func apiKeyInclusion() {
        let request = SearchRequest()
        #expect(queryItems(request, apiKey: nil)["apikey"] == nil)
        #expect(queryItems(request, apiKey: "")["apikey"] == nil)
        #expect(queryItems(request, apiKey: "abc123")["apikey"] == "abc123")
    }

    @Test("empty selections short-circuit instead of querying")
    func emptySelection() {
        var request = SearchRequest()
        request.categories = []
        #expect(builder.isEmptySelection(request))

        request.categories = [.general]
        request.purities = []
        #expect(builder.isEmptySelection(request))

        request.purities = [.sfw]
        #expect(!builder.isEmptySelection(request))
    }
}

// MARK: - Response hardening

@Suite("HTTP response hardening")
struct HTTPResponseHardeningTests {
    private func response(contentType: String, status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://wallhaven.cc/api/v1/search")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": contentType]
        )!
    }

    @Test("JSON content type is accepted")
    func acceptsJSON() {
        let body = Data(#"{"data":[],"meta":{}}"#.utf8)
        #expect(HTTPClient.isJSONResponse(response(contentType: "application/json"), body: body))
    }

    @Test("HTML body is rejected even with a 200 status")
    func rejectsHTML() {
        // Regression: Wallhaven serves an HTML "Too many requests" page.
        let body = Data("<!DOCTYPE html><html><head><title>Too many requests</title></head></html>".utf8)
        #expect(!HTTPClient.isJSONResponse(response(contentType: "text/html"), body: body))
        #expect(HTTPClient.looksLikeRateLimitPage(body))
    }

    @Test("body sniffing catches a mislabelled JSON payload")
    func sniffsJSONWithoutHeader() {
        let body = Data(#"  {"data":[]}"#.utf8)
        #expect(HTTPClient.isJSONResponse(response(contentType: "text/plain"), body: body))
    }

    @Test("rate-limit page is recognised")
    func detectsRateLimitPage() {
        let page = Data("<html><title>Too many requests</title></html>".utf8)
        #expect(HTTPClient.looksLikeRateLimitPage(page))

        let normal = Data(#"{"data":[]}"#.utf8)
        #expect(!HTTPClient.looksLikeRateLimitPage(normal))
    }

    @Test("error message is extracted from JSON or HTML")
    func extractsErrorMessage() {
        let json = Data(#"{"error":"Unauthorized"}"#.utf8)
        #expect(HTTPClient.errorMessage(from: json) == "Unauthorized")

        let html = Data("<html><head><title>It broke - wallhaven.cc</title></head></html>".utf8)
        let message = HTTPClient.errorMessage(from: html)
        #expect(message == "It broke - wallhaven.cc", "markup must not leak into the UI")
    }

    @Test("short retry-after is honoured, long ones surface as errors")
    func backoffPolicy() {
        #expect(HTTPClient.backoffDelay(attempt: 1) != nil)
        #expect(HTTPClient.backoffDelay(attempt: 1, retryAfter: 2) != nil)
        // Long waits must not block the UI silently.
        #expect(HTTPClient.backoffDelay(attempt: 1, retryAfter: 120) == nil)
    }
}

// MARK: - Retry policy

@Suite("Retry policy")
struct RetryPolicyTests {
    @Test("transient failures are retried")
    func retriesTransient() {
        #expect(HTTPClient.shouldRetry(.offline))
        #expect(HTTPClient.shouldRetry(.timedOut))
        #expect(HTTPClient.shouldRetry(.rateLimited(retryAfter: nil)))
        #expect(HTTPClient.shouldRetry(.invalidResponse))
        #expect(HTTPClient.shouldRetry(.server(status: 502, message: nil)))
        #expect(HTTPClient.shouldRetry(.server(status: 503, message: nil)))
        #expect(HTTPClient.shouldRetry(.server(status: -1, message: nil)))
    }

    @Test("permanent failures are not retried")
    func skipsPermanent() {
        #expect(!HTTPClient.shouldRetry(.notFound))
        #expect(!HTTPClient.shouldRetry(.unauthorized("x")))
        #expect(!HTTPClient.shouldRetry(.decoding("x")))
        #expect(!HTTPClient.shouldRetry(.cancelled))
        #expect(!HTTPClient.shouldRetry(.fileSystem("x")))
        #expect(!HTTPClient.shouldRetry(.server(status: 400, message: nil)))
    }

    @Test("attempts are bounded")
    func boundedAttempts() {
        #expect(HTTPClient.maxAttempts >= 2)
        #expect(HTTPClient.maxAttempts <= 5, "too many retries would feel like a hang")
    }
}

// MARK: - Type leniency (regression)

@Suite("Lenient numeric decoding")
struct LenientDecodingTests {
    /// Regression: the API sometimes sends `"per_page": "24"` (a string).
    /// A strict decode failed the whole page, which surfaced as
    /// "返回数据格式无法解析" on launch.
    @Test("string per_page does not fail the page")
    func stringPerPage() throws {
        let data = try fixtureData("search_string_per_page.json")
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: data)

        #expect(response.meta.perPage == 24, "the string \"24\" should be parsed as 24")
        #expect(response.meta.currentPage == 1)
        #expect(response.meta.lastPage == 100)
        #expect(!response.data.isEmpty, "items must still decode")
    }

    @Test("FlexibleInt accepts numbers, strings, doubles and null")
    func flexibleIntShapes() throws {
        func decode(_ json: String) throws -> Int? {
            struct Box: Decodable { let v: FlexibleInt
                enum CodingKeys: String, CodingKey { case v }
                init(from d: Decoder) throws {
                    let c = try d.container(keyedBy: CodingKeys.self)
                    v = try c.decode(FlexibleInt.self, forKey: .v)
                }
            }
            return try JSONDecoder().decode(Box.self, from: Data(json.utf8)).v.wrappedValue
        }

        #expect(try decode(#"{"v": 42}"#) == 42)
        #expect(try decode(#"{"v": "42"}"#) == 42)
        #expect(try decode(#"{"v": "  42  "}"#) == 42)
        #expect(try decode(#"{"v": 42.0}"#) == 42)
        #expect(try decode(#"{"v": null}"#) == nil)
        #expect(try decode(#"{"v": "abc"}"#) == nil, "garbage becomes nil, not a crash")
        #expect(try decode(#"{"v": {"nested": 1}}"#) == nil)
    }

    @Test("a missing numeric dimension degrades to zero")
    func missingDimension() throws {
        let json = """
        {"data":[{"id":"x1","path":"https://example.com/a.jpg",
        "resolution":"1920x1080","thumbs":{"large":"https://example.com/t.jpg"}}],
        "meta":{"current_page":1,"last_page":1,"per_page":24,"total":1}}
        """
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: Data(json.utf8))
        let item = try #require(response.data.first)
        #expect(item.dimensionX == 0)
        #expect(item.dimensionY == 0)
        #expect(item.views == nil)
        // Mapping must still succeed so the grid can show the item.
        #expect(item.toWallpaper(sourceID: "wallhaven") != nil)
    }

    @Test("a row without a usable path is dropped, not fatal")
    func unusableRowIsDropped() throws {
        let json = """
        {"data":[
          {"id":"good","path":"https://example.com/a.jpg","dimension_x":10,"dimension_y":10,
           "thumbs":{"large":"https://example.com/t.jpg"}},
          {"id":"nothumb","path":"https://example.com/b.jpg","dimension_x":10,"dimension_y":10}
        ],
        "meta":{"current_page":1,"last_page":1,"per_page":24,"total":2}}
        """
        let response = try JSONDecoder().decode(WallhavenSearchResponse.self, from: Data(json.utf8))
        let wallpapers = response.data.compactMap { $0.toWallpaper(sourceID: "wallhaven") }
        #expect(response.data.count == 2)
        #expect(wallpapers.count == 1, "the row without a thumbnail is skipped")
        #expect(wallpapers.first?.id == "good")
    }
}

// MARK: - Portrait preview correctness

/// Regression: the detail pane used Wallhaven's `large` thumbnail, which is a
/// fixed 16:9 **crop**. Portrait wallpapers were cut off ("显示不全"). The pane
/// now uses the aspect-preserving `original` variant.
@Suite("Preview variant selection")
struct PreviewVariantTests {
    private func decode(_ json: String) throws -> WallhavenWallpaper {
        try JSONDecoder().decode(WallhavenWallpaper.self, from: Data(json.utf8))
    }

    /// A portrait wallpaper as the API actually returns it: `large` is a 16:9
    /// crop while `original` keeps the real portrait ratio.
    private let portraitJSON = """
    {"id":"9oer21","path":"https://w.wallhaven.cc/full/9o/wallhaven-9oer21.jpg",
     "dimension_x":3956,"dimension_y":7016,"resolution":"3956x7016","ratio":"0.56",
     "thumbs":{"large":"https://th.wallhaven.cc/lg/9o/9oer21.jpg",
               "original":"https://th.wallhaven.cc/orig/9o/9oer21.jpg",
               "small":"https://th.wallhaven.cc/small/9o/9oer21.jpg"}}
    """

    @Test("portrait wallpapers preview with the aspect-preserving variant")
    func portraitUsesOriginal() throws {
        let wallpaper = try #require(try decode(portraitJSON).toWallpaper(sourceID: "wallhaven"))

        #expect(wallpaper.orientation == .portrait)
        #expect(wallpaper.previewURL.absoluteString.contains("/orig/"),
                "preview must use the non-cropped variant")
        #expect(wallpaper.thumbnailURL.absoluteString.contains("/lg/"),
                "the grid still uses the fixed-size crop")
        #expect(wallpaper.previewURL != wallpaper.thumbnailURL)
    }

    @Test("preview URL falls back to the grid thumbnail when no original exists")
    func fallbackWhenNoOriginal() throws {
        let json = """
        {"id":"abc","path":"https://example.com/a.jpg","dimension_x":1920,"dimension_y":1080,
         "thumbs":{"large":"https://example.com/lg.jpg","small":"https://example.com/sm.jpg"}}
        """
        let wallpaper = try #require(try decode(json).toWallpaper(sourceID: "wallhaven"))
        #expect(wallpaper.previewURL.absoluteString == "https://example.com/lg.jpg")
    }

    @Test("preview height is capped so metadata stays visible")
    func cappedPreviewHeight() {
        // Mirror the pane's layout rule; a very tall image must not exceed the cap.
        func height(aspectRatio: Double, width: CGFloat = 288, maxHeight: CGFloat = 260) -> CGFloat {
            let ratio = max(aspectRatio, 0.2)
            return min(width / ratio, maxHeight)
        }
        // 3956x7016 => 0.564
        #expect(height(aspectRatio: 0.564) == 260, "tall portrait is capped")
        // 1920x1080 => 1.78
        #expect(height(aspectRatio: 1.78) < 260)
        // Extreme panorama must still produce a sane positive height.
        #expect(height(aspectRatio: 20) > 0)
        // Degenerate ratio must not divide by zero.
        #expect(height(aspectRatio: 0) > 0)
    }
}

// MARK: - Keyword search behaviour

/// Regression: `sorting=toplist` combined with `q` ANDs the keyword onto the
/// toplist. Measured against the live API, "nature" went from 106,005 results
/// to 592 — the grid looked like the search was broken.
@Suite("Keyword search sorting")
struct KeywordSearchTests {
    private let builder = WallhavenQueryBuilder()

    private func items(_ request: SearchRequest) -> [String: String] {
        let url = builder.url(for: request, apiKey: nil)
        var result: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            result[item.name] = item.value ?? ""
        }
        return result
    }

    @Test("a keyword search no longer inherits the toplist filter")
    func searchDropsTopList() {
        var request = SearchRequest()
        request.sorting = .topList
        request.keywords = "nature"

        let query = items(request)
        #expect(query["sorting"] == "relevance", "a query must not be constrained to the toplist")
        #expect(query["topRange"] == nil, "topRange is meaningless without toplist")
    }

    @Test("browsing without keywords keeps the toplist")
    func browseKeepsTopList() {
        var request = SearchRequest()
        request.sorting = .topList
        request.keywords = ""

        let query = items(request)
        #expect(query["sorting"] == "toplist")
        #expect(query["topRange"] != nil)
    }

    @Test("an explicit non-toplist sort is preserved while searching")
    func explicitSortPreserved() {
        var request = SearchRequest()
        request.sorting = .views
        request.keywords = "forest"
        #expect(items(request)["sorting"] == "views")

        request.sorting = .dateAdded
        #expect(items(request)["sorting"] == "date_added")
    }

    @Test("whitespace-only keywords count as browsing")
    func blankKeywords() {
        var request = SearchRequest()
        request.sorting = .topList
        request.keywords = "   "
        let query = items(request)
        #expect(query["q"] == nil)
        #expect(query["sorting"] == "toplist")
    }

    @Test("filters are still applied alongside keywords")
    func filtersWithKeywords() {
        var request = SearchRequest()
        request.keywords = "nature"
        request.ratios = [.portrait]
        request.minimumResolution = .uhd4K
        request.categories = [.general]

        let query = items(request)
        #expect(query["q"] == "nature")
        #expect(query["ratios"] == "portrait")
        #expect(query["atleast"] == "3840x2160")
        #expect(query["categories"] == "100")
    }
}
