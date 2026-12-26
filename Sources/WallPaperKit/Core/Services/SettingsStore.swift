import Foundation
import Observation

/// How the image is scaled onto the desktop.
enum WallpaperScaling: String, CaseIterable, Identifiable, Sendable {
    case fill, fit, stretch, center

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fill: return "填充屏幕"
        case .fit: return "适应屏幕"
        case .stretch: return "拉伸铺满"
        case .center: return "居中"
        }
    }

    /// `NSWorkspace` desktop image options key for this mode.
    var desktopOptionKey: String {
        switch self {
        case .fill: return "NSImageScaleProportionallyUpOrDown"
        case .fit: return "NSImageScaleProportionallyUpOrDown"
        case .stretch: return "NSImageScaleAxesIndependently"
        case .center: return "NSImageScaleNone"
        }
    }
}

/// Where a wallpaper is applied when several displays are connected.
enum MultiScreenBehaviour: String, CaseIterable, Identifiable, Sendable {
    case allScreens, mainScreen, currentScreen

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .allScreens: return "所有屏幕"
        case .mainScreen: return "主屏幕"
        case .currentScreen: return "当前屏幕"
        }
    }
}

/// Persisted user preferences. Secrets live in the config file instead
/// (`ConfigFile`), so nothing sensitive goes through UserDefaults.
@Observable
final class SettingsStore {
    private enum Keys {
        static let downloadDirectory = "downloadDirectory"
        static let scaling = "wallpaperScaling"
        static let multiScreen = "multiScreenBehaviour"
        static let defaultSorting = "defaultSorting"
        static let defaultPurities = "defaultPurities"
        static let autoSetAfterDownload = "autoSetAfterDownload"
        static let rememberFilters = "rememberFilters"
    }

    private let defaults: UserDefaults
    /// Injected so tests use a throwaway file instead of the user's real
    /// config (which may hold an actual API key — asserting on it made the
    /// suite depend on the developer's machine state).
    private let config: ConfigFile

    /// Folder that downloads are written to.
    var downloadDirectory: URL {
        didSet { defaults.set(downloadDirectory.path, forKey: Keys.downloadDirectory) }
    }

    var scaling: WallpaperScaling {
        didSet { defaults.set(scaling.rawValue, forKey: Keys.scaling) }
    }

    var multiScreenBehaviour: MultiScreenBehaviour {
        didSet { defaults.set(multiScreenBehaviour.rawValue, forKey: Keys.multiScreen) }
    }

    var defaultSorting: SearchRequest.Sorting {
        didSet { defaults.set(defaultSorting.rawValue, forKey: Keys.defaultSorting) }
    }

    /// Purities applied to a fresh session.
    var defaultPurities: Set<SearchRequest.Purity> {
        didSet { defaults.set(defaultPurities.map(\.rawValue), forKey: Keys.defaultPurities) }
    }

    /// Automatically apply the wallpaper right after a successful download.
    var autoSetAfterDownload: Bool {
        didSet { defaults.set(autoSetAfterDownload, forKey: Keys.autoSetAfterDownload) }
    }

    /// Restore the last used filters on launch.
    var rememberFilters: Bool {
        didSet { defaults.set(rememberFilters, forKey: Keys.rememberFilters) }
    }

    /// Wallhaven API key, stored in the config file.
    ///
    /// Reading and writing go straight to `ConfigFile`: there is no separate
    /// "has key" flag to drift out of sync, which is what previously let the UI
    /// believe a key existed while the server silently dropped NSFW results.
    var wallhavenAPIKey: String {
        get { config.apiKey(for: WallhavenSource.identifier) ?? "" }
        set { config.setAPIKey(newValue, for: WallhavenSource.identifier) }
    }

    /// Whether an API key is actually configured, read from the config file.
    var hasStoredAPIKey: Bool {
        config.contains(WallhavenSource.identifier)
    }

    /// Where the API key lives, shown in Settings so it is easy to find/edit.
    var configFilePath: String { config.path }

    /// Kept for source compatibility with callers that refreshed a cached flag.
    /// With file-backed storage there is no cache to reconcile.
    func refreshAPIKeyPresence() {}

    init(defaults: UserDefaults = .standard, config: ConfigFile = .shared) {
        self.defaults = defaults
        self.config = config

        if let path = defaults.string(forKey: Keys.downloadDirectory), !path.isEmpty {
            self.downloadDirectory = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            self.downloadDirectory = Self.defaultDownloadDirectory
        }

        self.scaling = WallpaperScaling(rawValue: defaults.string(forKey: Keys.scaling) ?? "")
            ?? .fill
        self.multiScreenBehaviour = MultiScreenBehaviour(rawValue: defaults.string(forKey: Keys.multiScreen) ?? "")
            ?? .allScreens
        self.defaultSorting = SearchRequest.Sorting(rawValue: defaults.string(forKey: Keys.defaultSorting) ?? "")
            ?? .topList

        if let raw = defaults.stringArray(forKey: Keys.defaultPurities), !raw.isEmpty {
            self.defaultPurities = Set(raw.compactMap(SearchRequest.Purity.init(rawValue:)))
        } else {
            self.defaultPurities = [.sfw]
        }

        self.autoSetAfterDownload = defaults.bool(forKey: Keys.autoSetAfterDownload)
        self.rememberFilters = defaults.object(forKey: Keys.rememberFilters) as? Bool ?? true
        // API keys live in the config file, so nothing sensitive is read here.
    }

    /// `~/Pictures/WallPaper`, created on first access.
    static var defaultDownloadDirectory: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return pictures.appendingPathComponent("WallPaper", isDirectory: true)
    }

    /// Ensures the download directory exists and is writable.
    @discardableResult
    func ensureDownloadDirectory() throws -> URL {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if !fm.fileExists(atPath: downloadDirectory.path, isDirectory: &isDirectory) {
            try fm.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)
        } else if !isDirectory.boolValue {
            throw WallpaperError.fileSystem("下载路径不是文件夹")
        }
        guard fm.isWritableFile(atPath: downloadDirectory.path) else {
            throw WallpaperError.fileSystem("下载路径不可写，请重新选择")
        }
        return downloadDirectory
    }
}
