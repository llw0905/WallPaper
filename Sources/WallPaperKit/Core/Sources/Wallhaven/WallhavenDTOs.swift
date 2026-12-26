import Foundation

/// Wire format for `GET /api/v1/search`.
struct WallhavenSearchResponse: Decodable, Sendable {
    let data: [WallhavenWallpaper]
    let meta: WallhavenMeta
}

/// Wire format for `GET /api/v1/w/{id}`.
struct WallhavenDetailResponse: Decodable, Sendable {
    let data: WallhavenWallpaper
}

struct WallhavenMeta: Decodable, Sendable {
    let currentPage: Int
    let lastPage: Int
    let perPage: Int?
    let total: Int?
    let seed: String?

    enum CodingKeys: String, CodingKey {
        case currentPage = "current_page"
        case lastPage = "last_page"
        case perPage = "per_page"
        case total, seed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Wallhaven is inconsistent about numeric types here: `per_page` is
        // sometimes the string "24". Decoding leniently keeps one odd field
        // from failing the entire page.
        currentPage = container.decodeFlexibleInt(forKey: .currentPage) ?? 1
        lastPage = container.decodeFlexibleInt(forKey: .lastPage) ?? currentPage
        perPage = container.decodeFlexibleInt(forKey: .perPage)
        total = container.decodeFlexibleInt(forKey: .total)
        seed = try? container.decodeIfPresent(String.self, forKey: .seed)
    }
}

/// The error envelope Wallhaven returns, e.g. `{"error":"Unauthorized"}`.
struct WallhavenErrorResponse: Decodable, Sendable {
    let error: String
}

struct WallhavenWallpaper: Decodable, Sendable {
    let id: String
    let url: String?
    let shortURL: String?
    let views: Int?
    let favorites: Int?
    let source: String?
    let purity: String?
    let category: String?
    let dimensionX: Int
    let dimensionY: Int
    let resolution: String?
    let ratio: String?
    let fileSize: Int?
    let fileType: String?
    let createdAt: String?
    let path: String
    let colors: [String]?
    let thumbs: WallhavenThumbs?
    let uploader: WallhavenUploader?
    let tags: [WallhavenTag]?

    enum CodingKeys: String, CodingKey {
        case id, url, views, favorites, source, purity, category
        case shortURL = "short_url"
        case dimensionX = "dimension_x"
        case dimensionY = "dimension_y"
        case resolution, ratio, colors, thumbs, uploader, tags, path
        case fileSize = "file_size"
        case fileType = "file_type"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        path = try container.decode(String.self, forKey: .path)
        url = try? container.decodeIfPresent(String.self, forKey: .url)
        shortURL = try? container.decodeIfPresent(String.self, forKey: .shortURL)
        source = try? container.decodeIfPresent(String.self, forKey: .source)
        purity = try? container.decodeIfPresent(String.self, forKey: .purity)
        category = try? container.decodeIfPresent(String.self, forKey: .category)
        resolution = try? container.decodeIfPresent(String.self, forKey: .resolution)
        ratio = try? container.decodeIfPresent(String.self, forKey: .ratio)
        fileType = try? container.decodeIfPresent(String.self, forKey: .fileType)
        createdAt = try? container.decodeIfPresent(String.self, forKey: .createdAt)
        colors = try? container.decodeIfPresent([String].self, forKey: .colors)
        thumbs = try? container.decodeIfPresent(WallhavenThumbs.self, forKey: .thumbs)
        uploader = try? container.decodeIfPresent(WallhavenUploader.self, forKey: .uploader)
        tags = try? container.decodeIfPresent([WallhavenTag].self, forKey: .tags)

        // Numeric fields occasionally arrive as strings; treat a missing or
        // unparseable dimension as zero rather than failing the whole page.
        views = container.decodeFlexibleInt(forKey: .views)
        favorites = container.decodeFlexibleInt(forKey: .favorites)
        fileSize = container.decodeFlexibleInt(forKey: .fileSize)
        dimensionX = container.decodeFlexibleInt(forKey: .dimensionX) ?? 0
        dimensionY = container.decodeFlexibleInt(forKey: .dimensionY) ?? 0
    }
}

struct WallhavenThumbs: Decodable, Sendable {
    let large: String?
    let original: String?
    let small: String?
}

struct WallhavenUploader: Decodable, Sendable {
    let username: String?
    let group: String?
}

struct WallhavenTag: Decodable, Sendable {
    let id: Int?
    let name: String?
    let category: String?
}

// MARK: - Mapping to domain

extension WallhavenWallpaper {
    /// Converts the wire model into the source-agnostic `Wallpaper`.
    ///
    /// Wallhaven exposes two different kinds of thumbnail:
    /// - `large` / `small` are **fixed-size crops** (432×243 / 300×200), which
    ///   keep the masonry grid stable;
    /// - `original` **preserves the aspect ratio** (a portrait wallpaper gives
    ///   roughly 169×300).
    /// The detail pane needs the aspect-preserving one, otherwise a portrait
    /// wallpaper is cropped and looks broken.
    func toWallpaper(sourceID: String) -> Wallpaper? {
        guard let fullURL = URL(string: path) else { return nil }

        let thumbString = thumbs?.large ?? thumbs?.small ?? thumbs?.original
        guard let thumbnailURL = thumbString.flatMap(URL.init(string:)) else { return nil }

        // Prefer the aspect-preserving variant for previews.
        let previewURL = thumbs?.original.flatMap(URL.init(string:)) ?? thumbnailURL

        return Wallpaper(
            id: id,
            sourceID: sourceID,
            thumbnailURL: thumbnailURL,
            previewURL: previewURL,
            fullURL: fullURL,
            width: dimensionX,
            height: dimensionY,
            fileSize: fileSize,
            mimeType: fileType,
            colors: colors ?? [],
            category: category,
            purity: purity,
            views: views,
            favorites: favorites,
            pageURL: url.flatMap(URL.init(string:)) ?? URL(string: "https://wallhaven.cc/w/\(id)"),
            createdAt: Self.parseDate(createdAt)
        )
    }

    /// Wallhaven sends `"2026-11-15 11:14:52"` in UTC without a timezone marker.
    static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }
}
