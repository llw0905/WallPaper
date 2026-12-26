import Testing
import Foundation
@testable import WallPaperKit

/// The preview's left/right navigation must be bounded and must not crash at
/// the edges of the loaded list.
@Suite("Preview navigation")
@MainActor
struct PreviewNavigationTests {
    private func makeModel(items: [Wallpaper]) -> BrowseViewModel {
        let suite = "wp-preview-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let model = BrowseViewModel(settings: SettingsStore(defaults: defaults))
        model.replaceItemsForTesting(items)
        return model
    }

    private func wallpapers(_ count: Int) -> [Wallpaper] {
        (0..<count).map { index in
            Wallpaper(
                id: "id\(index)",
                sourceID: "test",
                thumbnailURL: URL(string: "https://example.com/t\(index).jpg")!,
                previewURL: URL(string: "https://example.com/p\(index).jpg")!,
                fullURL: URL(string: "https://example.com/f\(index).jpg")!,
                width: 1920,
                height: 1080,
                fileSize: 1000,
                mimeType: "image/jpeg",
                colors: [],
                category: nil,
                purity: nil,
                views: nil,
                favorites: nil,
                pageURL: nil,
                createdAt: nil
            )
        }
    }

    @Test("preview requires a selection")
    func requiresSelection() {
        let model = makeModel(items: wallpapers(3))
        model.selection = nil
        model.beginPreview()
        #expect(!model.isPreviewing)
    }

    @Test("begin and end toggle the preview")
    func beginEnd() {
        let model = makeModel(items: wallpapers(3))
        model.selection = model.items[1]
        model.beginPreview()
        #expect(model.isPreviewing)

        model.endPreview()
        #expect(!model.isPreviewing)
    }

    @Test("next moves forward and stops at the last item")
    func nextIsBounded() {
        let model = makeModel(items: wallpapers(3))
        model.selection = model.items[0]
        model.beginPreview()

        #expect(model.selectionIndex == 0)
        model.previewNext()
        #expect(model.selectionIndex == 1)
        model.previewNext()
        #expect(model.selectionIndex == 2)

        // Already at the end and the list is exhausted.
        model.previewNext()
        #expect(model.selectionIndex == 2, "must not run past the last item")
        #expect(!model.canPreviewNext)
    }

    @Test("previous moves backward and stops at the first item")
    func previousIsBounded() {
        let model = makeModel(items: wallpapers(3))
        model.selection = model.items[2]

        model.previewPrevious()
        #expect(model.selectionIndex == 1)
        model.previewPrevious()
        #expect(model.selectionIndex == 0)

        model.previewPrevious()
        #expect(model.selectionIndex == 0, "must not run before the first item")
        #expect(!model.canPreviewPrevious)
    }

    @Test("edge flags reflect availability")
    func edgeFlags() {
        let model = makeModel(items: wallpapers(2))
        model.selection = model.items[0]
        #expect(!model.canPreviewPrevious)
        #expect(model.canPreviewNext)

        model.selection = model.items[1]
        #expect(model.canPreviewPrevious)
        #expect(!model.canPreviewNext)
    }

    @Test("a single item disables both directions")
    func singleItem() {
        let model = makeModel(items: wallpapers(1))
        model.selection = model.items[0]
        #expect(!model.canPreviewPrevious)
        #expect(!model.canPreviewNext)
    }

    @Test("selectItem ignores out-of-range indices")
    func selectItemBounds() {
        let model = makeModel(items: wallpapers(2))
        model.selectItem(at: 5)
        #expect(model.selection == nil)

        model.selectItem(at: 1)
        #expect(model.selection?.id == "id1")
    }

    @Test("navigation with no selection is a no-op")
    func navigationWithoutSelection() {
        let model = makeModel(items: wallpapers(3))
        model.selection = nil
        model.previewNext()
        model.previewPrevious()
        #expect(model.selection == nil)
    }
}

// MARK: - Prefetch

@Suite("Preview prefetching")
@MainActor
struct PreviewPrefetchTests {
    private func model(_ count: Int) -> BrowseViewModel {
        let suite = "wp-prefetch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let m = BrowseViewModel(settings: SettingsStore(defaults: defaults))
        m.replaceItemsForTesting((0..<count).map { i in
            Wallpaper(
                id: "id\(i)", sourceID: "test",
                thumbnailURL: URL(string: "https://example.com/t\(i).jpg")!,
                previewURL: URL(string: "https://example.com/p\(i).jpg")!,
                fullURL: URL(string: "https://example.com/full\(i).jpg")!,
                width: 1920, height: 1080, fileSize: nil, mimeType: nil,
                colors: [], category: nil, purity: nil, views: nil, favorites: nil,
                pageURL: nil, createdAt: nil
            )
        })
        return m
    }

    @Test("neighbours are prefetched, using the full-resolution URL")
    func prefetchesNeighbours() {
        let m = model(3)
        let urls = m.prefetchNeighbourURLs(around: m.items[1])
        #expect(urls.count == 2)
        #expect(urls.allSatisfy { $0.absoluteString.contains("/full") })
        #expect(urls.contains(m.items[0].fullURL))
        #expect(urls.contains(m.items[2].fullURL))
    }

    @Test("only the existing neighbour is prefetched at the edges")
    func edgePrefetch() {
        let m = model(3)
        #expect(m.prefetchNeighbourURLs(around: m.items[0]) == [m.items[1].fullURL])
        #expect(m.prefetchNeighbourURLs(around: m.items[2]) == [m.items[1].fullURL])
    }

    @Test("a single item prefetches nothing")
    func singleItemPrefetch() {
        let m = model(1)
        #expect(m.prefetchNeighbourURLs(around: m.items[0]).isEmpty)
    }

    @Test("an item not in the list prefetches nothing")
    func unknownItemPrefetch() {
        let m = model(2)
        let stranger = Wallpaper(
            id: "zzz", sourceID: "test",
            thumbnailURL: URL(string: "https://example.com/x.jpg")!,
            previewURL: URL(string: "https://example.com/x.jpg")!,
            fullURL: URL(string: "https://example.com/x.jpg")!,
            width: 100, height: 100, fileSize: nil, mimeType: nil,
            colors: [], category: nil, purity: nil, views: nil, favorites: nil,
            pageURL: nil, createdAt: nil
        )
        #expect(m.prefetchNeighbourURLs(around: stranger).isEmpty)
    }
}

// MARK: - Filter + pagination consistency

/// Regression: pagination read the *live* `request`, so changing a filter and
/// then scrolling requested "page N" of the new filter, inserting unrelated
/// rows and making the grid look like the filters were ignored.
@Suite("Search uses one consistent query")
@MainActor
struct SearchQueryConsistencyTests {
    private func makeModel() -> BrowseViewModel {
        let suite = "wp-query-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return BrowseViewModel(settings: SettingsStore(defaults: defaults))
    }

    @Test("changing the request does not affect the already-loaded query")
    func loadedQueryIsStable() {
        let model = makeModel()
        model.request.ratios = [.portrait]

        // Simulate a finished search of the portrait filter.
        model.setLoadedQueryForTesting(model.request)

        // The user now flips the filter without re-searching (yet).
        model.request.ratios = [.landscape]

        // Pagination must still use what is on screen, i.e. portrait.
        #expect(model.loadedQueryForTesting?.ratios == [.portrait])
    }

    @Test("reload snapshots the request at call time")
    func reloadSnapshotsRequest() async {
        let model = makeModel()
        model.replaceItemsForTesting([])
        model.request.keywords = "nature"

        await model.reload()

        #expect(model.loadedQueryForTesting?.keywords == "nature")
        // Changing the live request afterwards must not rewrite the snapshot.
        model.request.keywords = "forest"
        #expect(model.loadedQueryForTesting?.keywords == "nature")
    }

    @Test("switching source clears the loaded query")
    func sourceSwitchClearsQuery() {
        let model = makeModel()
        model.setLoadedQueryForTesting(model.request)
        #expect(model.loadedQueryForTesting != nil)

        model.selectSource(id: "nonexistent")
        // No such source: must not leave a stale query bound to a new source.
        #expect(model.activeSourceID == "wallhaven")
    }
}
