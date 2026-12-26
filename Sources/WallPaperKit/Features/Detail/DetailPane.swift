import SwiftUI

/// Right-hand inspector for the selected wallpaper.
struct DetailPane: View {
    let wallpaper: Wallpaper
    let isDownloaded: Bool
    let isDownloading: Bool
    let isApplying: Bool
    let downloadDirectory: URL

    let onDownload: () -> Void
    let onSetWallpaper: () -> Void
    let onRevealInFinder: () -> Void
    let onOpenInBrowser: () -> Void
    let onOpenPreview: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    primaryActions
                    metadataGrid
                    if !wallpaper.colors.isEmpty {
                        colorSection
                    }
                    secondaryActions
                }
                .padding(16)
            }
        }
        .frame(width: Theme.Metrics.detailPaneWidth)
        .background(.background)
        .clipped()
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(wallpaper.resolutionLabel)
                    .font(Theme.Typography.detailTitle)
                Text(wallpaper.id)
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Components.IconButton(systemImage: "xmark", help: "关闭详情", action: onClose)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var preview: some View {
        // A fixed-height stage that the image is *fitted* into.
        //
        // The previous version sized the frame from `aspectRatio` and used the
        // grid thumbnail, which is a fixed 16:9 crop: a portrait wallpaper was
        // therefore cut off ("显示不全"). Using the aspect-preserving preview
        // plus `.fit` shows the whole image at any orientation.
        let available = Theme.Metrics.detailPaneWidth - 32
        let maxHeight: CGFloat = 260

        return ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(.quaternary.opacity(0.35))

            Components.Thumbnail(
                url: wallpaper.previewURL,
                maxPixelSize: 900,
                contentMode: .fit
            )
            .padding(2)
        }
        .frame(width: available, height: previewHeight(for: available, maxHeight: maxHeight))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        // Clicking the preview opens the window-filling view, which is the
        // expected affordance for "show me this properly".
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: onOpenPreview)
        .overlay(alignment: .bottomTrailing) {
            Button(action: onOpenPreview) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(5)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .padding(6)
            .help("全窗口预览（← → 切换）")
            .accessibilityLabel("全窗口预览")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("预览图，\(wallpaper.resolutionLabel)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("按下可全窗口预览")
    }

    /// Height of the preview stage: follows the image ratio but is capped, so a
    /// tall portrait wallpaper never pushes the metadata out of view.
    private func previewHeight(for width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let ratio = max(wallpaper.aspectRatio, 0.2)
        return min(width / ratio, maxHeight)
    }

    private var primaryActions: some View {
        VStack(spacing: 8) {
            Button {
                onSetWallpaper()
            } label: {
                HStack(spacing: 6) {
                    if isApplying {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "display")
                    }
                    Text(isApplying ? "正在设置…" : "设为桌面壁纸")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.wallpaperAccent)
            .disabled(isApplying)

            Button {
                onOpenPreview()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                    Text("全窗口预览")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help("占满整个窗口预览，← → 切换图片")

            Button {
                onDownload()
            } label: {
                HStack(spacing: 6) {
                    if isDownloading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: isDownloaded ? "checkmark.circle" : "arrow.down.circle")
                    }
                    Text(isDownloading ? "正在下载…" : (isDownloaded ? "再次下载" : "下载到本地"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isDownloading)
        }
    }

    private var metadataGrid: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("信息")
            infoRow("分辨率", wallpaper.resolutionLabel)
            infoRow("文件大小", ByteFormat.string(wallpaper.fileSize))
            infoRow("格式", wallpaper.fileExtension.uppercased())
            infoRow("比例", String(format: "%.2f", wallpaper.aspectRatio))
            if let category = wallpaper.category {
                infoRow("分类", category)
            }
            if let purity = wallpaper.purity {
                infoRow("纯净度", purityLabel(purity))
            }
            if let views = wallpaper.views {
                infoRow("浏览", views.formatted())
            }
            if let favorites = wallpaper.favorites {
                infoRow("收藏", favorites.formatted())
            }
            if let createdAt = wallpaper.createdAt {
                infoRow("上传", createdAt.formatted(date: .numeric, time: .omitted))
            }
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("主色")
            Components.ColorStrip(colors: wallpaper.colors, size: 20)
        }
    }

    private var secondaryActions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                onRevealInFinder()
            } label: {
                Label("在访达中显示", systemImage: "folder")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .disabled(!isDownloaded)
            .foregroundStyle(isDownloaded ? Color.primary : Color.secondary)

            Button {
                onOpenInBrowser()
            } label: {
                Label("在浏览器中打开", systemImage: "safari")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)

            Text("下载位置：\(downloadDirectory.lastPathComponent)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(downloadDirectory.path)
        }
    }

    // MARK: Small pieces

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.sectionTitle)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(Theme.Typography.detailMeta)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    private func purityLabel(_ raw: String) -> String {
        switch raw {
        case "sfw": return "安全"
        case "sketchy": return "略敏感"
        case "nsfw": return "成人"
        default: return raw
        }
    }
}
