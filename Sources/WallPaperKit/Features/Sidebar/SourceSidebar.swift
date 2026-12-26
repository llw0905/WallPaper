import SwiftUI

/// Left sidebar: wallpaper sources plus quick browse presets.
struct SourceSidebar: View {
    let sources: [WallpaperSource]
    let activeSourceID: String
    @Binding var request: SearchRequest
    let onSelectSource: (String) -> Void
    let onApplyPreset: () -> Void

    var body: some View {
        List {
            Section("壁纸来源") {
                ForEach(sources, id: \.id) { source in
                    sourceRow(source)
                }
            }

            Section("快速浏览") {
                presetRow(
                    title: "热门榜",
                    systemImage: "flame",
                    isActive: request.sorting == .topList && request.keywords.isEmpty
                ) {
                    request.sorting = .topList
                    request.keywords = ""
                    onApplyPreset()
                }

                presetRow(
                    title: "最新上传",
                    systemImage: "clock",
                    isActive: request.sorting == .dateAdded && request.keywords.isEmpty
                ) {
                    request.sorting = .dateAdded
                    request.keywords = ""
                    onApplyPreset()
                }

                presetRow(
                    title: "随机漫游",
                    systemImage: "dice",
                    isActive: request.sorting == .random
                ) {
                    request.sorting = .random
                    request.keywords = ""
                    onApplyPreset()
                }

                presetRow(
                    title: "竖版壁纸",
                    systemImage: "rectangle.portrait",
                    isActive: request.ratios == [.portrait]
                ) {
                    request.ratios = [.portrait]
                    onApplyPreset()
                }

                presetRow(
                    title: "4K 及以上",
                    systemImage: "4k.tv",
                    isActive: request.minimumResolution == .uhd4K
                ) {
                    request.minimumResolution = .uhd4K
                    onApplyPreset()
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(
            min: Theme.Metrics.sidebarMinWidth,
            ideal: Theme.Metrics.sidebarIdealWidth
        )
    }

    private func sourceRow(_ source: WallpaperSource) -> some View {
        Button {
            onSelectSource(source.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 12))
                    .foregroundStyle(source.id == activeSourceID ? Color.wallpaperAccent : .secondary)
                Text(source.displayName)
                    .font(.system(size: 12.5, weight: source.id == activeSourceID ? .semibold : .regular))
                Spacer()
                if source.id == activeSourceID {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.wallpaperAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(source.summary.isEmpty ? source.displayName : source.summary)
    }

    private func presetRow(
        title: String,
        systemImage: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 12))
                    .foregroundStyle(isActive ? Color.wallpaperAccent : .secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
