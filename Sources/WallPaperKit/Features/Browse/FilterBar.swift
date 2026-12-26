import SwiftUI

/// Compact filter controls shown under the toolbar.
///
/// Only controls the active source supports are rendered, which is what makes
/// adding a new wallpaper site cheap: the UI adapts automatically.
struct FilterBar: View {
    @Binding var request: SearchRequest
    let capabilities: SourceCapabilities
    let hasAPIKey: Bool
    /// Receives the exact query the user just configured.
    ///
    /// Passing the value (instead of only signalling) removes a whole class of
    /// bugs: `reload()` used to snapshot the shared mutable `request`, so a
    /// Binding write that had not propagated yet was searched with stale
    /// filters — the UI showed 敏感+成人 while only 成人 was sent (856 instead
    /// of 900 results).
    let onApply: (SearchRequest) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if capabilities.contains(.categories) {
                categoryPicker
            }

            if capabilities.contains(.purity) {
                purityPicker
            }

            if capabilities.contains(.sorting) {
                sortingPicker
            }

            if capabilities.contains(.ratios) {
                ratioPicker
            }

            if capabilities.contains(.minimumResolution) {
                resolutionPicker
            }

            Spacer(minLength: 0)

            if request.purities.contains(.nsfw) && !hasAPIKey {
                // Be explicit that results are *missing*, not merely gated:
                // Wallhaven drops NSFW rows server-side without an error, so
                // the count silently comes up short (measured: 44 vs 800+).
                Label("未配置 API Key，成人结果会被服务端丢弃", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .help("Wallhaven 在未提供 API Key 时会静默过滤 NSFW 结果，导致数量偏少。请到设置填写你自己的 API Key。")
                    .accessibilityLabel("未配置 API Key，成人结果会被服务端丢弃，请在设置中填写")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }

    // MARK: Controls

    private var categoryPicker: some View {
        Menu {
            ForEach(SearchRequest.ContentCategory.allCases) { category in
                Button {
                    toggleCategory(category)
                } label: {
                    if request.categories.contains(category) {
                        Label(category.displayName, systemImage: "checkmark")
                    } else {
                        Text(category.displayName)
                    }
                }
            }
        } label: {
            filterLabel(
                title: categoryTitle,
                systemImage: "square.grid.2x2"
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("选择壁纸分类")
    }

    private var purityPicker: some View {
        Menu {
            // Explicit buttons with a visible checkmark, not `Toggle`s: a
            // Toggle inside a Menu can render as selected while its binding
            // does not fire, which silently sent the wrong purity mask.
            ForEach(SearchRequest.Purity.allCases) { purity in
                Button {
                    togglePurity(purity)
                } label: {
                    if request.purities.contains(purity) {
                        Label(purity.displayName, systemImage: "checkmark")
                    } else {
                        Text(purity.displayName)
                    }
                }
            }
            if !hasAPIKey {
                Divider()
                Text("「成人」需要 API Key")
            }
        } label: {
            filterLabel(title: purityTitle, systemImage: "shield")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("选择内容纯净度")
    }

    private var sortingPicker: some View {
        Menu {
            ForEach(availableSortings) { sorting in
                Button {
                    request.sorting = sorting
                    onApply(request)
                } label: {
                    if request.sorting == sorting {
                        Label(sorting.displayName, systemImage: "checkmark")
                    } else {
                        Text(sorting.displayName)
                    }
                }
            }

            if request.sorting.supportsTopRange && capabilities.contains(.topRange) {
                Divider()
                Menu("时间范围") {
                    ForEach(SearchRequest.TopRange.allCases) { range in
                        Button {
                            request.topRange = range
                            onApply(request)
                        } label: {
                            if request.topRange == range {
                                Label(range.displayName, systemImage: "checkmark")
                            } else {
                                Text(range.displayName)
                            }
                        }
                    }
                }
            }
        } label: {
            filterLabel(title: request.sorting.displayName, systemImage: "arrow.up.arrow.down")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("排序方式")
    }

    private var ratioPicker: some View {
        Menu {
            Button("不限") {
                request.ratios = []
                onApply(request)
            }
            Divider()
            ForEach(SearchRequest.AspectFilter.allCases) { ratio in
                Button {
                    toggleRatio(ratio)
                } label: {
                    if request.ratios.contains(ratio) {
                        Label(ratio.displayName, systemImage: "checkmark")
                    } else {
                        Text(ratio.displayName)
                    }
                }
            }
        } label: {
            filterLabel(
                title: request.ratios.isEmpty ? "比例" : "比例 \(request.ratios.count)",
                systemImage: "aspectratio"
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("按画面比例筛选")
    }

    private var resolutionPicker: some View {
        Menu {
            Button("不限") {
                request.minimumResolution = nil
                onApply(request)
            }
            Divider()
            ForEach(SearchRequest.ResolutionFilter.allCases) { resolution in
                Button {
                    request.minimumResolution = resolution
                    onApply(request)
                } label: {
                    if request.minimumResolution == resolution {
                        Label(resolution.displayName, systemImage: "checkmark")
                    } else {
                        Text(resolution.displayName)
                    }
                }
            }
        } label: {
            filterLabel(
                title: request.minimumResolution?.displayName ?? "分辨率",
                systemImage: "rectangle.expand.vertical"
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("最低分辨率")
    }

    private func filterLabel(title: String, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).font(.system(size: 10, weight: .medium))
            Text(title).font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.6), in: Capsule())
    }

    // MARK: Mutations

    /// All of these mutate a local copy, write it back, then hand that exact
    /// value to `onApply`. The previous `Binding` setters called `onApply()` with
    /// no payload, so `reload()` could snapshot the pre-change `request`.

    private func toggleCategory(_ category: SearchRequest.ContentCategory) {
        if request.categories.contains(category) {
            // Never allow an empty selection: it would return nothing.
            guard request.categories.count > 1 else { return }
            request.categories.remove(category)
        } else {
            request.categories.insert(category)
        }
        onApply(request)
    }

    private func togglePurity(_ purity: SearchRequest.Purity) {
        if request.purities.contains(purity) {
            guard request.purities.count > 1 else { return }
            request.purities.remove(purity)
        } else {
            request.purities.insert(purity)
        }
        onApply(request)
    }

    private func toggleRatio(_ ratio: SearchRequest.AspectFilter) {
        if request.ratios.contains(ratio) {
            request.ratios.remove(ratio)
        } else {
            request.ratios.insert(ratio)
        }
        onApply(request)
    }

    // MARK: Titles

    private var availableSortings: [SearchRequest.Sorting] {
        var result: [SearchRequest.Sorting] = [.topList, .dateAdded, .views, .favorites]
        if capabilities.contains(.random) { result.append(.random) }
        if capabilities.contains(.keywords) { result.append(.relevance) }
        return result
    }

    private var categoryTitle: String {
        if request.categories.count == SearchRequest.ContentCategory.allCases.count {
            return "全部分类"
        }
        if request.categories.count == 1, let only = request.categories.first {
            return only.displayName
        }
        return "分类 \(request.categories.count)"
    }

    private var purityTitle: String {
        if request.purities == [.sfw] { return "安全" }
        if request.purities.count == 1, let only = request.purities.first {
            return only.displayName
        }
        return "纯净度 \(request.purities.count)"
    }
}
