import SwiftUI

/// The main window: sidebar + wallpaper grid + optional detail inspector.
struct BrowseView: View {
    @Environment(SettingsStore.self) private var settings
    /// Opens the real Settings window (⌘,), which is a normal macOS window with
    /// its own close button — unlike a `.sheet`, which on macOS has no visible
    /// dismiss control at all.
    @Environment(\.openSettings) private var openSettings
    @State private var viewModel: BrowseViewModel?
    @State private var searchText = ""

    var body: some View {
        Group {
            if let viewModel {
                content(viewModel)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 940, minHeight: 600)
        .task {
            if viewModel == nil {
                let created = BrowseViewModel(settings: settings)
                viewModel = created
                await created.reload()
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ model: BrowseViewModel) -> some View {
        @Bindable var model = model

        ZStack {
            splitView(model)

            // The window-filling preview replaces the whole UI (sidebar, grid,
            // toolbar and detail pane) instead of opening a separate window, so
            // it genuinely "fills the app".
            if model.isPreviewing, let wallpaper = model.selection {
                FullWindowPreview(
                    wallpaper: wallpaper,
                    position: model.selectionIndex ?? 0,
                    total: model.items.count,
                    isDownloaded: model.isDownloaded(wallpaper),
                    isDownloading: model.isDownloading(wallpaper),
                    isApplying: model.isApplying(wallpaper),
                    canGoPrevious: model.canPreviewPrevious,
                    canGoNext: model.canPreviewNext,
                    prefetchURLs: model.prefetchNeighbourURLs(around: wallpaper),
                    onPrevious: { model.previewPrevious() },
                    onNext: { model.previewNext() },
                    onClose: { model.endPreview() },
                    onDownload: { Task { await model.download(wallpaper) } },
                    onSetWallpaper: { Task { await model.setAsWallpaper(wallpaper) } },
                    onOpenInBrowser: { model.openInBrowser(wallpaper) }
                )
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.isPreviewing)
        .background {
            // Arrow keys / Esc only exist while the preview is on screen, so
            // they never steal keystrokes from the search field.
            if model.isPreviewing {
                PreviewKeyHandler(
                    onPrevious: { model.previewPrevious() },
                    onNext: { model.previewNext() },
                    onClose: { model.endPreview() }
                )
            }
        }
    }

    @ViewBuilder
    private func splitView(_ model: BrowseViewModel) -> some View {
        @Bindable var model = model

        NavigationSplitView {
            SourceSidebar(
                sources: model.sources,
                activeSourceID: model.activeSourceID,
                request: $model.request,
                onSelectSource: { id in
                    model.selectSource(id: id)
                },
                onApplyPreset: {
                    Task { await model.reload() }
                }
            )
        } detail: {
            HStack(spacing: 0) {
                mainPane(model)

                if let selection = model.selection {
                    Divider()
                    DetailPane(
                        wallpaper: selection,
                        isDownloaded: model.isDownloaded(selection),
                        isDownloading: model.isDownloading(selection),
                        isApplying: model.isApplying(selection),
                        downloadDirectory: settings.downloadDirectory,
                        onDownload: { Task { await model.download(selection) } },
                        onSetWallpaper: { Task { await model.setAsWallpaper(selection) } },
                        onRevealInFinder: { model.revealInFinder(selection) },
                        onOpenInBrowser: { model.openInBrowser(selection) },
                        onOpenPreview: { model.beginPreview() },
                        onClose: { model.selection = nil }
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .navigationTitle(model.isPreviewing ? "" : model.activeSourceName)
            .navigationSubtitle(model.isPreviewing ? "" : subtitle(model))
            .toolbar {
                if !model.isPreviewing {
                    toolbar(model)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    FilterBar(
                        request: $model.request,
                        capabilities: model.capabilities,
                        hasAPIKey: settings.hasStoredAPIKey,
                        onApply: { applied in
                            // Search exactly what was just configured, so a
                            // not-yet-propagated Binding can never win.
                            model.request = applied
                            Task { await model.reload() }
                        }
                    )
                    Divider().opacity(0.5)
                }
                .background(.bar)
            }
            .overlay(alignment: .bottom) {
                toastOverlay(model)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.selection?.globalID)
        // Menu commands are the reliable way to trigger these actions (and the
        // accessible path for keyboard users); they were previously posted but
        // never observed, so ⌘R did nothing.
        .onReceive(NotificationCenter.default.publisher(for: .wallPaperReload)) { _ in
            Task { await model.reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .wallPaperApplySelection)) { _ in
            guard let selection = model.selection else { return }
            Task { await model.setAsWallpaper(selection) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .wallPaperPreviewSelection)) { _ in
            model.beginPreview()
        }
        .onReceive(NotificationCenter.default.publisher(for: .wallPaperDownloadSelection)) { _ in
            guard let selection = model.selection else { return }
            Task { await model.download(selection) }
        }
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: "搜索壁纸，例如 nature、minimal"
        )
        .onSubmit(of: .search) {
            let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            model.request.keywords = keyword
            // Keep the sort chip honest: the query builder switches a toplist
            // request to relevance when keywords are present, so reflecting
            // that here prevents the toolbar from claiming a sort that is not
            // in effect.
            if !keyword.isEmpty, model.request.sorting == .topList {
                model.request.sorting = .relevance
            }
            Task { await model.reload() }
        }
        .onChange(of: searchText) { _, newValue in
            // Clearing the field returns to browsing.
            if newValue.isEmpty, !model.request.keywords.isEmpty {
                model.request.keywords = ""
                Task { await model.reload() }
            }
        }
    }

    // MARK: Main pane

    @ViewBuilder
    private func mainPane(_ model: BrowseViewModel) -> some View {
        @Bindable var model = model

        ZStack {
            if model.needsConfiguration {
                Components.StatusView(
                    systemImage: "key",
                    title: "需要配置 API Key",
                    message: "该来源需要 API Key 才能使用。请在设置中填写后重试。",
                    actionTitle: "打开设置",
                    action: { openSettings() }
                )
            } else if model.isLoadingFirstPage && model.items.isEmpty {
                skeletonGrid
            } else if let message = model.errorMessage, model.items.isEmpty {
                Components.StatusView(
                    systemImage: "wifi.exclamationmark",
                    title: "加载失败",
                    message: message,
                    actionTitle: "重试",
                    action: { Task { await model.reload() } }
                )
            } else if model.items.isEmpty {
                Components.StatusView(
                    systemImage: "photo.on.rectangle.angled",
                    title: "没有找到壁纸",
                    message: "试试更换关键词，或放宽分类、纯净度与比例筛选。",
                    actionTitle: "清除筛选",
                    action: {
                        model.request = SearchRequest(
                            sorting: settings.defaultSorting,
                            purities: settings.defaultPurities
                        )
                        searchText = ""
                        Task { await model.reload() }
                    }
                )
            } else {
                grid(model)
            }

            // Non-blocking error banner when rows are already visible.
            if let message = model.errorMessage, !model.items.isEmpty {
                VStack {
                    Components.ErrorBanner(
                        message: message,
                        retry: { Task { await model.reload() } },
                        dismiss: { model.clearError() }
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func grid(_ model: BrowseViewModel) -> some View {
        // Rows are laid out explicitly instead of using LazyVGrid(.adaptive):
        // adaptive sizing let the last column drift past the trailing edge and
        // be clipped, and `.flexible()` columns then sized the final card
        // differently from its neighbours. Fixed card widths inside an HStack
        // give every tile an identical size and keep the grid inside the pane.
        GeometryReader { proxy in
            let layout = GridLayout(width: proxy.size.width)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.grid) {
                    ForEach(Array(layout.rows(of: model.items).enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: Theme.Spacing.grid) {
                            ForEach(row) { wallpaper in
                                card(wallpaper, model: model, width: layout.cardWidth)
                            }
                            // Keeps a partially filled final row left-aligned.
                            if row.count < layout.columnCount {
                                ForEach(0..<(layout.columnCount - row.count), id: \.self) { _ in
                                    Color.clear.frame(width: layout.cardWidth, height: 1)
                                }
                            }
                        }
                        .frame(width: layout.contentWidth, alignment: .leading)
                    }
                }
                // Pinning the exact width stops any child from widening the row
                // and pushing the last column past the visible edge.
                .frame(width: layout.contentWidth, alignment: .leading)
                .padding(Theme.Spacing.grid)

                footer(model)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func card(_ wallpaper: Wallpaper, model: BrowseViewModel, width: CGFloat) -> some View {
        WallpaperCard(
            wallpaper: wallpaper,
            isSelected: model.selection?.globalID == wallpaper.globalID,
            isDownloading: model.isDownloading(wallpaper),
            isApplying: model.isApplying(wallpaper),
            isDownloaded: model.isDownloaded(wallpaper),
            onSelect: {
                model.selection = model.selection?.globalID == wallpaper.globalID
                    ? nil
                    : wallpaper
            },
            onPreview: {
                model.selection = wallpaper
                model.beginPreview()
            },
            onDownload: { Task { await model.download(wallpaper) } },
            onSetWallpaper: { Task { await model.setAsWallpaper(wallpaper) } }
        )
        .frame(width: width)
        .task {
            await model.loadMoreIfNeeded(currentItem: wallpaper)
        }
    }

    /// Computes a fixed column count and card width that always fit the width.
    private struct GridLayout {
        let columnCount: Int
        let cardWidth: CGFloat
        /// Exact width of one row (cards + gaps), excluding outer padding.
        var contentWidth: CGFloat {
            cardWidth * CGFloat(columnCount) + Theme.Spacing.grid * CGFloat(max(0, columnCount - 1))
        }

        init(width: CGFloat) {
            let spacing = Theme.Spacing.grid
            let usable = max(0, width - spacing * 2)

            // Largest column count whose cards still meet the minimum width.
            var count = 1
            for candidate in 1...8 {
                let totalSpacing = spacing * CGFloat(candidate - 1)
                let candidateWidth = (usable - totalSpacing) / CGFloat(candidate)
                if candidateWidth < Theme.Grid.minCardWidth { break }
                count = candidate
            }

            let totalSpacing = spacing * CGFloat(count - 1)
            self.columnCount = count
            // Clamped so the row can never exceed the available width.
            self.cardWidth = max(120, min((usable - totalSpacing) / CGFloat(count), usable))
        }

        /// Splits items into fixed-size rows.
        func rows(of items: [Wallpaper]) -> [[Wallpaper]] {
            guard columnCount > 0 else { return [] }
            return stride(from: 0, to: items.count, by: columnCount).map { index in
                Array(items[index..<min(index + columnCount, items.count)])
            }
        }
    }

    @ViewBuilder
    private func footer(_ model: BrowseViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("加载更多…").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(.vertical, 18)
        } else if model.reachedEnd, model.items.count > 8 {
            Text("已经到底了")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.vertical, 18)
        }
    }

    private var skeletonGrid: some View {
        GeometryReader { proxy in
            let layout = GridLayout(width: proxy.size.width)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.grid) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(alignment: .top, spacing: Theme.Spacing.grid) {
                            ForEach(0..<layout.columnCount, id: \.self) { _ in
                                Components.SkeletonCard()
                                    .frame(width: layout.cardWidth)
                            }
                        }
                    }
                }
                .padding(Theme.Spacing.grid)
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ model: BrowseViewModel) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                Task { await model.reload() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新加载当前结果")
            .disabled(model.isLoadingFirstPage)

            SettingsLink {
                Label("设置", systemImage: "gearshape")
            }
            .help("打开设置（⌘,）")
        }
    }

    // MARK: Toast

    @ViewBuilder
    private func toastOverlay(_ model: BrowseViewModel) -> some View {
        if let toast = model.toast {
            HStack(spacing: 8) {
                Image(systemName: toast.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(toast.kind == .success ? Color.green : Color.orange)
                Text(toast.message)
                    .font(.system(size: 12))
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(2.6))
                model.dismissToast()
            }
        }
    }

    // MARK: Subtitle

    private func subtitle(_ model: BrowseViewModel) -> String {
        if let total = model.totalCount {
            return "\(total.formatted()) 张壁纸"
        }
        return model.request.keywords.isEmpty ? "" : "“\(model.request.keywords)”"
    }
}
