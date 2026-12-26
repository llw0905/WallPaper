import Foundation

/// A source-agnostic query.
///
/// The UI builds one of these; each source adapter translates it into its own
/// query parameters and silently drops whatever it cannot honour (as advertised
/// by `SourceCapabilities`).
struct SearchRequest: Hashable, Sendable {
    /// Free-text keywords. Empty means "browse".
    var keywords: String = ""
    var sorting: Sorting = .topList
    var page: Int = 1

    /// Content categories to include.
    var categories: Set<ContentCategory> = [.general, .anime, .people]
    /// Purity levels to include.
    var purities: Set<Purity> = [.sfw]
    /// Aspect-ratio filters, empty means any.
    var ratios: Set<AspectFilter> = []
    /// Minimum resolution filter, nil means any.
    var minimumResolution: ResolutionFilter?
    /// Hex colour filter (`#RRGGBB`), nil means any.
    var color: String?

    enum Sorting: String, Sendable, CaseIterable, Identifiable {
        case dateAdded = "date_added"
        case relevance
        case random
        case views
        case favorites
        case topList = "toplist"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .dateAdded: return "最新"
            case .relevance: return "相关度"
            case .random: return "随机"
            case .views: return "浏览最多"
            case .favorites: return "收藏最多"
            case .topList: return "热门榜"
            }
        }

        /// Only `toplist` accepts a `topRange` window.
        var supportsTopRange: Bool { self == .topList }
    }

    /// Time window for `toplist` sorting.
    enum TopRange: String, Sendable, CaseIterable, Identifiable {
        case oneDay = "1d"
        case threeDays = "3d"
        case oneWeek = "1w"
        case oneMonth = "1M"
        case threeMonths = "3M"
        case sixMonths = "6M"
        case oneYear = "1y"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .oneDay: return "最近 24 小时"
            case .threeDays: return "最近 3 天"
            case .oneWeek: return "最近 1 周"
            case .oneMonth: return "最近 1 个月"
            case .threeMonths: return "最近 3 个月"
            case .sixMonths: return "最近 6 个月"
            case .oneYear: return "最近 1 年"
            }
        }
    }

    var topRange: TopRange = .oneMonth

    enum ContentCategory: String, Sendable, CaseIterable, Identifiable {
        case general, anime, people

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .general: return "通用"
            case .anime: return "动漫"
            case .people: return "人物"
            }
        }
    }

    enum Purity: String, Sendable, CaseIterable, Identifiable {
        case sfw, sketchy, nsfw

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .sfw: return "安全"
            case .sketchy: return "略敏感"
            case .nsfw: return "成人"
            }
        }

        /// NSFW requires an account API key on Wallhaven.
        var requiresAPIKey: Bool { self == .nsfw }
    }

    /// Aspect-ratio buckets expressed the way Wallhaven names them.
    enum AspectFilter: String, Sendable, CaseIterable, Identifiable {
        case landscape = "landscape"
        case portrait = "portrait"
        case widescreen16x9 = "16x9"
        case widescreen16x10 = "16x10"
        case ultrawide21x9 = "21x9"
        case tall9x16 = "9x16"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .landscape: return "横版"
            case .portrait: return "竖版"
            case .widescreen16x9: return "16:9"
            case .widescreen16x10: return "16:10"
            case .ultrawide21x9: return "21:9"
            case .tall9x16: return "9:16"
            }
        }
    }

    /// Minimum-resolution presets.
    enum ResolutionFilter: String, Sendable, CaseIterable, Identifiable {
        case fullHD = "1920x1080"
        case quadHD = "2560x1440"
        case uhd4K = "3840x2160"
        case uhd5K = "5120x2880"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .fullHD: return "1080p 及以上"
            case .quadHD: return "1440p 及以上"
            case .uhd4K: return "4K 及以上"
            case .uhd5K: return "5K 及以上"
            }
        }

        var width: Int {
            switch self {
            case .fullHD: return 1920
            case .quadHD: return 2560
            case .uhd4K: return 3840
            case .uhd5K: return 5120
            }
        }
    }

    /// True when the request has no filters beyond the defaults.
    var isDefault: Bool {
        keywords.isEmpty
            && sorting == .topList
            && categories == [.general, .anime, .people]
            && purities == [.sfw]
            && ratios.isEmpty
            && minimumResolution == nil
            && color == nil
    }

    /// A copy advanced to the given page, used by infinite scrolling.
    func page(_ newPage: Int) -> SearchRequest {
        var copy = self
        copy.page = newPage
        return copy
    }
}

/// One page of results plus the metadata needed to paginate.
struct WallpaperPage: Sendable {
    let items: [Wallpaper]
    let page: Int
    let lastPage: Int
    let totalCount: Int?
    /// Opaque cursor some APIs hand back for "keep going" style pagination.
    let nextCursor: String?

    var hasMore: Bool {
        if nextCursor != nil { return true }
        return page < lastPage
    }

    static func empty(page: Int = 1) -> WallpaperPage {
        WallpaperPage(items: [], page: page, lastPage: page, totalCount: 0, nextCursor: nil)
    }
}

/// What a given source can actually do. The UI hides unsupported controls.
struct SourceCapabilities: OptionSet, Sendable, Hashable {
    let rawValue: Int

    static let keywords = SourceCapabilities(rawValue: 1 << 0)
    static let categories = SourceCapabilities(rawValue: 1 << 1)
    static let purity = SourceCapabilities(rawValue: 1 << 2)
    static let sorting = SourceCapabilities(rawValue: 1 << 3)
    static let ratios = SourceCapabilities(rawValue: 1 << 4)
    static let minimumResolution = SourceCapabilities(rawValue: 1 << 5)
    static let color = SourceCapabilities(rawValue: 1 << 6)
    static let random = SourceCapabilities(rawValue: 1 << 7)
    static let topRange = SourceCapabilities(rawValue: 1 << 8)

    static let all: SourceCapabilities = [
        .keywords, .categories, .purity, .sorting, .ratios,
        .minimumResolution, .color, .random, .topRange,
    ]
}
