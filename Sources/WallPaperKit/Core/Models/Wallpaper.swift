import Foundation

/// A wallpaper normalised across every source.
///
/// This is the single type the UI works with. Each source adapter is responsible
/// for mapping its own API payload into this shape, which is what keeps the UI
/// layer free of source-specific details.
struct Wallpaper: Identifiable, Hashable, Sendable {
    /// Source-local identifier (e.g. a Wallhaven id such as `21j38m`).
    let id: String
    /// Which source produced this item. Combined with `id` this is globally unique.
    let sourceID: String

    /// Grid thumbnail. Fixed-size boxes on Wallhaven (e.g. 432x243), so the
    /// masonry grid never reflows — but it is **cropped**, so it must not be
    /// used where the whole image has to be visible.
    let thumbnailURL: URL
    /// Aspect-preserving preview, used by the detail pane.
    ///
    /// Wallhaven's `thumbs.original` keeps the real aspect ratio (a portrait
    /// wallpaper gives something like 169x300) while `thumbs.large` is a fixed
    /// 16:9 crop. Falls back to `thumbnailURL` when no such variant exists.
    let previewURL: URL
    /// The full-resolution original, used for download and for "set as wallpaper".
    let fullURL: URL

    let width: Int
    let height: Int
    /// Server-reported file size in bytes, when the source exposes it.
    let fileSize: Int?
    /// MIME type such as `image/jpeg`, when available.
    let mimeType: String?
    /// Dominant colours as `#RRGGBB`, used for the colour swatch strip.
    let colors: [String]

    /// Human-readable category, e.g. `general` / `anime` / `people`.
    let category: String?
    /// Purity marker as reported by the source: `sfw`, `sketchy`, `nsfw`.
    let purity: String?

    let views: Int?
    let favorites: Int?
    /// Page on the origin site, opened by "Open in browser".
    let pageURL: URL?
    let createdAt: Date?

    /// Globally unique identity across sources.
    var globalID: String { "\(sourceID):\(id)" }

    var resolutionLabel: String { "\(width)×\(height)" }

    /// Pixel count, used to pick sensible download targets.
    var pixelCount: Int { width * height }

    /// Best-effort file extension, derived from the MIME type then the URL path.
    var fileExtension: String {
        if let mimeType, let ext = Self.extensionByMIME[mimeType.lowercased()] {
            return ext
        }
        let pathExt = fullURL.pathExtension.lowercased()
        if !pathExt.isEmpty, pathExt.count <= 5, pathExt.allSatisfy({ $0.isLetter || $0.isNumber }) {
            return pathExt
        }
        return "jpg"
    }

    var aspectRatio: Double {
        guard height > 0 else { return 1 }
        return Double(width) / Double(height)
    }

    /// Broad orientation bucket, handy for filtering and for the card layout.
    var orientation: Orientation {
        let ratio = aspectRatio
        if ratio > 1.15 { return .landscape }
        if ratio < 0.87 { return .portrait }
        return .square
    }

    enum Orientation: String, Sendable, CaseIterable {
        case landscape, portrait, square

        var displayName: String {
            switch self {
            case .landscape: return "横版"
            case .portrait: return "竖版"
            case .square: return "方形"
            }
        }
    }

    private static let extensionByMIME: [String: String] = [
        "image/jpeg": "jpg",
        "image/jpg": "jpg",
        "image/png": "png",
        "image/webp": "webp",
        "image/gif": "gif",
        "image/avif": "avif",
        "image/bmp": "bmp",
    ]
}

extension Wallpaper {
    /// A stable, filesystem-safe base name such as `wallhaven-21j38m`.
    var downloadBaseName: String {
        let raw = "\(sourceID)-\(id)"
        return raw.sanitisedFileName
    }
}

extension String {
    /// Strips path separators and characters that macOS rejects in file names.
    var sanitisedFileName: String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|")
            .union(.controlCharacters)
            .union(.newlines)
        let cleaned = unicodeScalars.map { forbidden.contains($0) ? "-" : Character($0) }
        let result = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        // Guard against "." / ".." and empty names.
        if result.isEmpty || result == "." || result == ".." { return "wallpaper" }
        return String(result.prefix(120))
    }
}
