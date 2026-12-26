import Foundation
import AppKit
import Observation

/// Drives the grid: searching, pagination, selection, download and wallpaper setting.
///
/// All mutations happen on the main actor so SwiftUI sees a consistent snapshot.
@MainActor
@Observable
final class BrowseViewModel {
    // MARK: Dependencies

    private let registry: SourceRegistry
    private let settings: SettingsStore
    private let manager: WallpaperManager

    // MARK: Observable state

    /// The source currently being browsed.
    private(set) var activeSourceID: String
    /// Current query; the UI binds directly to this.
    var request: SearchRequest
    /// Loaded items, in display order.
    private(set) var items: [Wallpaper] = []
    /// Selected item, shown in the detail pane.
    var selection: Wallpaper?
    /// Whether the window-filling preview overlay is showing.
    private(set) var isPreviewing = false

    private(set) var isLoadingFirstPage = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    private(set) var totalCount: Int?
    /// Set once the source reports no further pages.
    private(set) var reachedEnd = false
    private(set) var needsConfiguration = false

    /// Per-item transient state so the UI can show spinners/toasts per card.
    private(set) var downloadingIDs: Set<String> = []
    private(set) var applyingIDs: Set<String> = []
    /// Item currently downloaded in this session, mapped to its file URL.
    private(set) var downloadedFiles: [String: URL] = [:]
    /// Last success message for the toast.
    private(set) var toast: Toast?

    private var currentPage = 0
    /// Monotonic token: responses from superseded searches are discarded.
    private var searchGeneration = 0
    /// The exact query the currently displayed results belong to.
    ///
    /// Pagination must reuse *this* rather than reading the mutable `request`:
    /// otherwise a filter change followed by a scroll asks for "page 3" of a
    /// brand-new filter, so the grid jumps into the middle of unrelated results
    /// and appears to ignore the filters.
    private var loadedRequest: SearchRequest?
    /// Cancellable pagination task, cancelled the moment a new search starts.
    private var paginationTask: Task<Void, Never>?

    struct Toast: Identifiable, Equatable {
        enum Kind { case success, failure }
        let id = UUID()
        let kind: Kind
        let message: String
    }

    // MARK: Init

    init(
        registry: SourceRegistry = .shared,
        settings: SettingsStore,
        manager: WallpaperManager = WallpaperManager()
    ) {
        self.registry = registry
        self.settings = settings
        self.manager = manager

        let firstSource = registry.all.first
        self.activeSourceID = firstSource?.id ?? "wallhaven"
        self.request = SearchRequest(
            sorting: settings.defaultSorting,
            purities: settings.defaultPurities
        )
    }

    // MARK: Derived

    var sources: [WallpaperSource] { registry.all }

    var activeSource: WallpaperSource? { registry.source(id: activeSourceID) }

    var activeSourceName: String { activeSource?.displayName ?? activeSourceID }

    var capabilities: SourceCapabilities { activeSource?.capabilities ?? [] }

    /// True when the current query yields no rows and we are not loading.
    var isEmpty: Bool { items.isEmpty && !isLoadingFirstPage && errorMessage == nil }

    /// Effective "adult content needs a key" warning.
    var showsNSFWKeyWarning: Bool {
        request.purities.contains(.nsfw) && !settings.hasStoredAPIKey
    }

    // MARK: Source switching

    func selectSource(id: String) {
        guard id != activeSourceID, registry.source(id: id) != nil else { return }
        activeSourceID = id
        paginationTask?.cancel()
        paginationTask = nil
        loadedRequest = nil
        items = []
        selection = nil
        downloadedFiles.removeAll()
        Task { await reload() }
    }

    // MARK: Searching

    /// Reloads page 1, replacing existing results.
    func reload() async {
        searchGeneration &+= 1
        let generation = searchGeneration

        // Stop any in-flight pagination from the previous query. Without this,
        // its response can land after the new search and merge unrelated rows.
        paginationTask?.cancel()
        paginationTask = nil
        isLoadingMore = false

        // Snapshot now: `request` is mutable and the user may change filters
        // while this await is suspended.
        let query = request
        loadedRequest = query

        currentPage = 0
        reachedEnd = false
        errorMessage = nil
        isLoadingFirstPage = true
        isLoadingMore = false
        defer { if generation == searchGeneration { isLoadingFirstPage = false } }

        guard let source = activeSource else {
            errorMessage = "没有可用的壁纸来源"
            return
        }

        needsConfiguration = !(await source.isConfigured())
        if needsConfiguration {
            items = []
            errorMessage = nil
            return
        }

        do {
            let page = try await source.search(query.page(1))
            guard generation == searchGeneration else { return }
            items = deduplicated(page.items)
            currentPage = page.page
            totalCount = page.totalCount
            reachedEnd = !page.hasMore || page.items.isEmpty
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            guard generation == searchGeneration else { return }
            items = []
            errorMessage = Self.message(for: error)
            totalCount = nil
        }
    }

    /// Loads the next page; safe to call repeatedly while scrolling.
    func loadMoreIfNeeded(currentItem: Wallpaper) async {
        guard !isLoadingMore, !isLoadingFirstPage, !reachedEnd else { return }
        // Trigger a little before the very last row so scrolling stays smooth.
        guard let index = items.firstIndex(of: currentItem), index >= items.count - 6 else { return }
        await loadNextPage()
    }

    func loadNextPage() async {
        guard !isLoadingMore, !isLoadingFirstPage, !reachedEnd, let source = activeSource else { return }
        // Page into the results actually on screen, never into a filter the
        // user just picked but which has not been searched yet.
        guard let query = loadedRequest else { return }
        let generation = searchGeneration
        isLoadingMore = true
        defer { if generation == searchGeneration { isLoadingMore = false } }

        do {
            let next = try await source.search(query.page(currentPage + 1))
            guard generation == searchGeneration else { return }
            let merged = deduplicated(items + next.items)
            // No new rows means the source is exhausted even if it claims more pages.
            if merged.count == items.count {
                reachedEnd = true
            } else {
                items = merged
                currentPage = next.page
                reachedEnd = !next.hasMore
            }
            totalCount = next.totalCount ?? totalCount
        } catch is CancellationError {
            return
        } catch {
            guard generation == searchGeneration else { return }
            // A pagination failure must not wipe the rows already on screen.
            errorMessage = Self.message(for: error)
        }
    }

    // MARK: Actions

    func download(_ wallpaper: Wallpaper) async {
        guard !downloadingIDs.contains(wallpaper.globalID) else { return }
        downloadingIDs.insert(wallpaper.globalID)
        defer { downloadingIDs.remove(wallpaper.globalID) }

        do {
            let directory = try settings.ensureDownloadDirectory()
            let file = try await manager.download(wallpaper, to: directory)
            downloadedFiles[wallpaper.globalID] = file
            toast = Toast(kind: .success, message: "已下载到 \(file.lastPathComponent)")

            if settings.autoSetAfterDownload {
                await applyWallpaper(wallpaper, existingFile: file, silentSuccess: true)
            }
        } catch {
            toast = Toast(kind: .failure, message: Self.message(for: error))
        }
    }

    func setAsWallpaper(_ wallpaper: Wallpaper) async {
        await applyWallpaper(
            wallpaper,
            existingFile: downloadedFiles[wallpaper.globalID],
            silentSuccess: false
        )
    }

    private func applyWallpaper(_ wallpaper: Wallpaper, existingFile: URL?, silentSuccess: Bool) async {
        guard !applyingIDs.contains(wallpaper.globalID) else { return }
        applyingIDs.insert(wallpaper.globalID)
        defer { applyingIDs.remove(wallpaper.globalID) }

        do {
            let file = try await manager.prepareImage(for: wallpaper, existingFile: existingFile)
            let screens = DesktopApplier.targetScreens(
                for: settings.multiScreenBehaviour,
                current: NSScreen.main
            )
            try DesktopApplier.apply(imageURL: file, to: screens, scaling: settings.scaling)
            if !silentSuccess {
                toast = Toast(kind: .success, message: "已设为桌面壁纸")
            }
        } catch {
            toast = Toast(kind: .failure, message: Self.message(for: error))
        }
    }

    func revealInFinder(_ wallpaper: Wallpaper) {
        guard let file = downloadedFiles[wallpaper.globalID] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    func openInBrowser(_ wallpaper: Wallpaper) {
        guard let url = wallpaper.pageURL else { return }
        NSWorkspace.shared.open(url)
    }

    func clearError() {
        errorMessage = nil
    }

    func dismissToast() {
        toast = nil
    }

    func isDownloaded(_ wallpaper: Wallpaper) -> Bool {
        downloadedFiles[wallpaper.globalID] != nil
    }

    func isDownloading(_ wallpaper: Wallpaper) -> Bool {
        downloadingIDs.contains(wallpaper.globalID)
    }

    func isApplying(_ wallpaper: Wallpaper) -> Bool {
        applyingIDs.contains(wallpaper.globalID)
    }

    // MARK: Full-window preview

    /// Index of the currently selected item within the loaded list.
    var selectionIndex: Int? {
        guard let selection else { return nil }
        return items.firstIndex(of: selection)
    }

    var canPreviewPrevious: Bool {
        guard let index = selectionIndex else { return false }
        return index > 0
    }

    var canPreviewNext: Bool {
        guard let index = selectionIndex else { return false }
        return index < items.count - 1
    }

    /// Opens the window-filling preview for the current selection.
    func beginPreview() {
        guard selection != nil else { return }
        isPreviewing = true
    }

    func endPreview() {
        isPreviewing = false
    }

    /// Moves the preview (and the detail pane) to the previous item.
    func previewPrevious() {
        guard let index = selectionIndex, index > 0 else { return }
        selection = items[index - 1]
    }

    /// Moves the preview (and the detail pane) to the next item.
    ///
    /// Reaching the end of the loaded list triggers another page load, so the
    /// user can keep arrowing through results without closing the preview.
    func previewNext() {
        guard let index = selectionIndex else { return }
        if index < items.count - 1 {
            selection = items[index + 1]
        } else if !reachedEnd && !isLoadingMore {
            Task {
                await loadNextPage()
                if let current = selectionIndex, current < items.count - 1 {
                    selection = items[current + 1]
                }
            }
        }
    }

    /// Original-image URLs of the items before and after `wallpaper`.
    /// Used to prefetch so ← / → switching does not stall on a multi-MB file.
    func prefetchNeighbourURLs(around wallpaper: Wallpaper) -> [URL] {
        guard let index = items.firstIndex(of: wallpaper) else { return [] }
        var urls: [URL] = []
        if index + 1 < items.count { urls.append(items[index + 1].fullURL) }
        if index > 0 { urls.append(items[index - 1].fullURL) }
        return urls
    }

    /// Selects the wallpaper at `index` (used by the preview's position dots).
    func selectItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        selection = items[index]
    }

    /// Test seams for the query/result binding.
    var loadedQueryForTesting: SearchRequest? { loadedRequest }

    func setLoadedQueryForTesting(_ request: SearchRequest) {
        loadedRequest = request
    }

    /// Test seam: replaces the loaded items without touching the network.
    func replaceItemsForTesting(_ newItems: [Wallpaper]) {
        items = newItems
    }

    // MARK: Helpers

    /// Removes duplicates that can appear across page boundaries.
    private func deduplicated(_ list: [Wallpaper]) -> [Wallpaper] {
        var seen = Set<String>()
        var result: [Wallpaper] = []
        result.reserveCapacity(list.count)
        for item in list where seen.insert(item.globalID).inserted {
            result.append(item)
        }
        return result
    }

    static func message(for error: Error) -> String {
        if let wallpaperError = error as? WallpaperError {
            return wallpaperError.errorDescription ?? "发生未知错误"
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
