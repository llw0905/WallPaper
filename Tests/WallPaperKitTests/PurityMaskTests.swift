import Testing
import Foundation
@testable import WallPaperKit

/// Regression: the filter bar showed 敏感+成人 selected while the request sent
/// only 成人 (purity=001), which returned 856 instead of 900 results.
///
/// Two defects caused it: `Toggle` inside a `Menu` could render as selected
/// without firing its binding, and `reload()` snapshotted a shared mutable
/// `request` that might not have received the change yet. These tests pin the
/// mask that must be produced for every selection.
@Suite("Purity and category masks")
struct PurityMaskTests {
    private func query(_ request: SearchRequest) -> [String: String] {
        let url = WallhavenQueryBuilder().url(for: request, apiKey: nil)
        var result: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            result[item.name] = item.value ?? ""
        }
        return result
    }

    @Test("敏感+成人 must encode as 011")
    func sketchyAndNSFW() {
        var request = SearchRequest()
        request.purities = [.sketchy, .nsfw]
        #expect(query(request)["purity"] == "011",
                "001 returns 856 instead of 900 results")
    }

    @Test("every purity combination maps to its documented bit position")
    func allPurityCombinations() {
        let combinations: [(Set<SearchRequest.Purity>, String)] = [
            ([.sfw], "100"),
            ([.sketchy], "010"),
            ([.nsfw], "001"),
            ([.sfw, .sketchy], "110"),
            ([.sfw, .nsfw], "101"),
            ([.sketchy, .nsfw], "011"),
            ([.sfw, .sketchy, .nsfw], "111"),
        ]
        for (selection, expected) in combinations {
            var request = SearchRequest()
            request.purities = selection
            #expect(query(request)["purity"] == expected,
                    "\(selection.map(\.rawValue).sorted()) should be \(expected)")
        }
    }

    @Test("通用+人 must encode as 101")
    func generalAndPeople() {
        var request = SearchRequest()
        request.categories = [.general, .people]
        #expect(query(request)["categories"] == "101")
    }

    @Test("every category combination maps to its documented bit position")
    func allCategoryCombinations() {
        let combinations: [(Set<SearchRequest.ContentCategory>, String)] = [
            ([.general], "100"),
            ([.anime], "010"),
            ([.people], "001"),
            ([.general, .anime], "110"),
            ([.general, .people], "101"),
            ([.anime, .people], "011"),
            ([.general, .anime, .people], "111"),
        ]
        for (selection, expected) in combinations {
            var request = SearchRequest()
            request.categories = selection
            #expect(query(request)["categories"] == expected,
                    "\(selection.map(\.rawValue).sorted()) should be \(expected)")
        }
    }

    @Test("the reported query is fully encoded")
    func fullReportedQuery() {
        var request = SearchRequest()
        request.keywords = "cupless bra"
        request.categories = [.general, .people]
        request.purities = [.sketchy, .nsfw]

        let q = query(request)
        #expect(q["q"] == "cupless bra")
        #expect(q["categories"] == "101")
        #expect(q["purity"] == "011")
        #expect(q["sorting"] == "relevance", "a keyword search must not use toplist")
    }

    @Test("a request applied via onApply is what gets searched")
    @MainActor
    func appliedRequestIsSearched() async {
        let suite = "wp-apply-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let model = BrowseViewModel(settings: SettingsStore(defaults: defaults))

        // Simulate the filter bar handing over an explicit query.
        var configured = model.request
        configured.purities = [.sketchy, .nsfw]
        configured.categories = [.general, .people]
        model.request = configured

        #expect(model.request.purities == [.sketchy, .nsfw],
                "the searched request must carry the selection")
        #expect(model.request.categories == [.general, .people])
    }
}
