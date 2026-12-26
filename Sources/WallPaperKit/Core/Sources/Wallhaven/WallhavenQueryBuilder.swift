import Foundation

/// Translates the source-agnostic `SearchRequest` into Wallhaven query params.
///
/// Verified behaviours this encodes:
/// - `categories` / `purity` are **bitmasks**: general=100, anime=010, people=001
///   and sfw=100, sketchy=010, nsfw=001.
/// - An unknown `sorting` value is silently ignored by the API, so values are
///   validated against a whitelist here rather than trusting the server.
/// - `topRange` only applies when `sorting=toplist`.
/// - Without an API key the server silently drops NSFW results instead of
///   erroring, so the UI warns about that separately.
struct WallhavenQueryBuilder {
    static let baseURL = URL(string: "https://wallhaven.cc/api/v1/search")!

    /// Wallhaven's accepted `sorting` values. Anything else is ignored by the API.
    static let validSorting: Set<String> = [
        "date_added", "relevance", "random", "views", "favorites", "toplist",
    ]

    /// Wallhaven returns HTTP 500 for `page=0` and HTTP 400 for absurdly large
    /// pages, so the value is clamped here rather than trusted from the caller.
    static func clampedPage(_ page: Int) -> Int {
        min(max(1, page), 1_000)
    }

    /// Builds the full request URL for a search.
    func url(for request: SearchRequest, apiKey: String?) -> URL {
        var components = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = []

        let keywords = request.keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keywords.isEmpty {
            items.append(.init(name: "q", value: keywords))
        }

        var sorting = Self.validSorting.contains(request.sorting.rawValue)
            ? request.sorting.rawValue
            : SearchRequest.Sorting.dateAdded.rawValue
        // `relevance` is meaningless without a query; Wallhaven silently falls
        // back to its default, which makes the UI's sort label lie.
        if sorting == SearchRequest.Sorting.relevance.rawValue, keywords.isEmpty {
            sorting = SearchRequest.Sorting.dateAdded.rawValue
        }

        // Verified against the live API: combining `q` with `sorting=toplist`
        // ANDs the keyword onto the toplist, so "nature" returned 592 items
        // while the same query with `date_added` returned 106,005. Searching
        // must not be silently constrained to the toplist, so a query switches
        // the default sort to relevance.
        if !keywords.isEmpty, sorting == SearchRequest.Sorting.topList.rawValue {
            sorting = SearchRequest.Sorting.relevance.rawValue
        }
        items.append(.init(name: "sorting", value: sorting))

        if sorting == "toplist", request.sorting.supportsTopRange {
            items.append(.init(name: "topRange", value: request.topRange.rawValue))
        }

        let categories = Self.bitmask(
            order: [.general, .anime, .people],
            selected: request.categories
        )
        items.append(.init(name: "categories", value: categories))

        let purity = Self.bitmask(
            order: [.sfw, .sketchy, .nsfw],
            selected: request.purities
        )
        items.append(.init(name: "purity", value: purity))

        if !request.ratios.isEmpty {
            // Deterministic ordering keeps the URL stable (and testable).
            let ratios = SearchRequest.AspectFilter.allCases
                .filter { request.ratios.contains($0) }
                .map(\.rawValue)
                .joined(separator: ",")
            items.append(.init(name: "ratios", value: ratios))
        }

        if let minimum = request.minimumResolution {
            items.append(.init(name: "atleast", value: "\(minimum.width)x\(minimum.width * 9 / 16)"))
        }

        if let color = Self.normalisedColor(request.color) {
            items.append(.init(name: "colors", value: color))
        }

        items.append(.init(name: "page", value: String(Self.clampedPage(request.page))))

        if let apiKey, !apiKey.isEmpty {
            items.append(.init(name: "apikey", value: apiKey))
        }

        components.queryItems = items
        return components.url!
    }

    /// Builds a bitmask string such as `"110"` for the selected values.
    static func bitmask<Value: Hashable>(order: [Value], selected: Set<Value>) -> String {
        order.map { selected.contains($0) ? "1" : "0" }.joined()
    }

    /// Wallhaven expects a bare hex value; strip `#` and validate.
    static func normalisedColor(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return hex.lowercased()
    }

    /// A bitmask of all-zeroes returns nothing, which is almost never intended.
    /// Callers use this to short-circuit into an empty page instead of a request.
    func isEmptySelection(_ request: SearchRequest) -> Bool {
        request.categories.isEmpty || request.purities.isEmpty
    }
}
