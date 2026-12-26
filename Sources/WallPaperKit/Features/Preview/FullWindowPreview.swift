import SwiftUI
import AppKit

/// A wallpaper preview that fills the **entire application window**, with
/// keyboard navigation between results.
///
/// It is a layer inside the app window rather than a macOS full-screen window:
/// the toolbar is hidden, the sidebar and grid are removed from layout, and the
/// image is fitted to the whole window. Pressing Esc (or the close control)
/// returns to the browser without leaving full screen or losing the selection.
struct FullWindowPreview: View {
    let wallpaper: Wallpaper
    let position: Int
    let total: Int
    let isDownloaded: Bool
    let isDownloading: Bool
    let isApplying: Bool
    let canGoPrevious: Bool
    let canGoNext: Bool
    /// URLs of the neighbouring items, prefetched so ← / → feel instant.
    let prefetchURLs: [URL]

    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    let onDownload: () -> Void
    let onSetWallpaper: () -> Void
    let onOpenInBrowser: () -> Void

    @State private var loadedImage: NSImage?
    @State private var isLoading = true
    @State private var failed = false
    /// Download progress of the original image, 0...1 (nil until known).
    @State private var downloadProgress: Double?
    /// Geometry of the window, used to pick a sensible decode size.
    @State private var viewSize: CGSize = .zero
    @State private var showsChrome = true
    @State private var infoExpanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            imageLayer

            // Chrome fades out while the pointer is idle so the wallpaper can be
            // judged on its own.
            if showsChrome {
                chrome
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active:
                withAnimation(animation) { showsChrome = true }
            case .ended:
                withAnimation(animation) { showsChrome = false }
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { viewSize = proxy.size }
                    .onChange(of: proxy.size) { _, newValue in viewSize = newValue }
            }
        }
        .task(id: wallpaper.globalID) {
            await load()
            prefetchNeighbours()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("全窗口预览，\(wallpaper.resolutionLabel)")
    }

    // MARK: Image

    @ViewBuilder
    private var imageLayer: some View {
        if let loadedImage {
            Image(nsImage: loadedImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(0)
                .transition(.opacity)
        } else if failed {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30, weight: .light))
                Text("预览图加载失败")
                    .font(.system(size: 13))
            }
            .foregroundStyle(.white.opacity(0.75))
        } else {
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                if let downloadProgress {
                    // Downloading the original can take a moment on a large
                    // file, so show real progress instead of an idle spinner.
                    VStack(spacing: 5) {
                        ProgressView(value: downloadProgress)
                            .progressViewStyle(.linear)
                            .frame(width: 180)
                        Text("正在加载原图 \(Int(downloadProgress * 100))%")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.65))
                    }
                } else {
                    Text("正在加载原图…")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            bottomBar
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Text(wallpaper.resolutionLabel)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)

            Text("\(position + 1) / \(total)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.white.opacity(0.12), in: Capsule())

            Spacer()

            Button {
                withAnimation(animation) { infoExpanded.toggle() }
            } label: {
                Image(systemName: infoExpanded ? "info.circle.fill" : "info.circle")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.85))
            .help("显示/隐藏信息")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .help("关闭预览（Esc）")
            .accessibilityLabel("关闭预览")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.55), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        )
    }

    private var bottomBar: some View {
        HStack(alignment: .bottom, spacing: 16) {
            infoPanel

            Spacer()

            HStack(spacing: 10) {
                iconButton(
                    systemImage: "chevron.left",
                    help: "上一张（←）",
                    enabled: canGoPrevious,
                    action: onPrevious
                )

                Button {
                    onSetWallpaper()
                } label: {
                    HStack(spacing: 6) {
                        if isApplying {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: "display")
                        }
                        Text(isApplying ? "正在设置…" : "设为桌面壁纸")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(Color.wallpaperAccent.opacity(isApplying ? 0.5 : 0.95), in: Capsule())
                .disabled(isApplying)

                Button {
                    onDownload()
                } label: {
                    ZStack {
                        Circle().fill(.white.opacity(0.14))
                        if isDownloading {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: isDownloaded ? "checkmark" : "arrow.down")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .disabled(isDownloading)
                .help(isDownloaded ? "已下载，可再次下载" : "下载到本地")
                .accessibilityLabel(isDownloaded ? "已下载" : "下载到本地")

                iconButton(
                    systemImage: "chevron.right",
                    help: "下一张（→）",
                    enabled: canGoNext,
                    action: onNext
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 40)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private var infoPanel: some View {
        if infoExpanded {
            VStack(alignment: .leading, spacing: 5) {
                Text(wallpaper.resolutionLabel)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)

                HStack(spacing: 8) {
                    metaChip(ByteFormat.string(wallpaper.fileSize))
                    metaChip(wallpaper.fileExtension.uppercased())
                    if let category = wallpaper.category {
                        metaChip(category)
                    }
                }

                if !wallpaper.colors.isEmpty {
                    Components.ColorStrip(colors: wallpaper.colors, size: 10)
                        .padding(.top, 1)
                }

                Button {
                    onOpenInBrowser()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "safari")
                        Text("在浏览器中打开")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(10)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
            .frame(maxWidth: 260, alignment: .leading)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(.white.opacity(0.12), in: Capsule())
    }

    private func iconButton(
        systemImage: String,
        help: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.white.opacity(enabled ? 0.14 : 0.06))
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.3))
            }
            .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Loading

    private func load() async {
        // The preview must show the ORIGINAL image, not a ~300 px thumbnail
        // scaled up to fill the window. Decoding is still bounded by the
        // window's pixel size so a 5599×3149 JPEG does not allocate ~70 MB.
        let target = FullImageLoader.decodeTarget(
            forViewSize: viewSize == .zero ? CGSize(width: 1400, height: 900) : viewSize,
            scale: NSScreen.main?.backingScaleFactor ?? 2
        )

        if let cached = FullImageLoader.shared.cachedImage(
            for: wallpaper.fullURL,
            maxPixelSize: target
        ) {
            loadedImage = cached
            isLoading = false
            downloadProgress = nil
            return
        }

        isLoading = true
        failed = false
        loadedImage = nil
        downloadProgress = nil

        // A hard deadline: originals can be ~10 MB on a poor connection, and a
        // spinner that never resolves is worse than a lower-resolution image.
        // The detail thumbnail is shown instead if the original does not arrive.
        let deadline = Duration.seconds(25)

        do {
            let loaded = try await withTimeout(deadline) {
                try await FullImageLoader.shared.image(
                    for: wallpaper.fullURL,
                    maxPixelSize: target,
                    onProgress: { fraction in
                        Task { @MainActor in
                            downloadProgress = fraction < 1 ? fraction : nil
                        }
                    }
                )
            }
            guard !Task.isCancelled else { return }
            withAnimation(animation) {
                loadedImage = loaded.image
                isLoading = false
                downloadProgress = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            downloadProgress = nil
            await showFallbackImage(reason: error)
        }
    }

    /// Shows the aspect-preserving preview thumbnail when the original fails
    /// or times out, so the overlay always ends in a visible image.
    private func showFallbackImage(reason: Error) async {
        if let cached = ThumbnailLoader.shared.cachedImage(for: wallpaper.previewURL) {
            loadedImage = cached
            isLoading = false
            return
        }
        do {
            let image = try await ThumbnailLoader.shared.image(
                for: wallpaper.previewURL,
                maxPixelSize: 1600
            )
            guard !Task.isCancelled else { return }
            loadedImage = image
            isLoading = false
        } catch {
            failed = true
            isLoading = false
        }
    }

    /// Races an operation against a deadline.
    ///
    /// The losing side is cancelled, which is why the loaders must handle
    /// cancellation correctly rather than leaving waiters suspended.
    private func withTimeout<T: Sendable>(
        _ duration: Duration,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: duration)
                throw WallpaperError.timedOut
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw WallpaperError.timedOut
            }
            return result
        }
    }

    /// Warms the cache for the previous/next originals in the background.
    private func prefetchNeighbours() {
        guard !prefetchURLs.isEmpty else { return }
        let target = FullImageLoader.decodeTarget(
            forViewSize: viewSize == .zero ? CGSize(width: 1400, height: 900) : viewSize,
            scale: NSScreen.main?.backingScaleFactor ?? 2
        )
        Task { await FullImageLoader.shared.prefetch(urls: prefetchURLs, maxPixelSize: target) }
    }

    private var animation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }
}
