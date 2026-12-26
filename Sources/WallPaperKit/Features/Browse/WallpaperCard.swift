import SwiftUI

/// One wallpaper tile in the grid.
///
/// Fixed footprint: because Wallhaven thumbnails are uniform boxes, every card
/// is the same size, so scrolling never reflows the layout.
struct WallpaperCard: View {
    let wallpaper: Wallpaper
    let isSelected: Bool
    let isDownloading: Bool
    let isApplying: Bool
    let isDownloaded: Bool

    let onSelect: () -> Void
    let onPreview: () -> Void
    let onDownload: () -> Void
    let onSetWallpaper: () -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.inline) {
            thumbnail
            metadata
        }
        .padding(Theme.Spacing.cardPadding)
        .panelBackground(isSelected: isSelected)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Grid.cornerRadius + 4))
        // A single click selects. Opening the preview is deliberately NOT bound
        // to a double click: combining count:1 and count:2 gestures made the
        // plain click unreliable (the recogniser waits for the double-click
        // timeout). Preview has explicit entry points instead — the toolbar,
        // the ⇧⌘Y shortcut, the card context menu and the detail pane button.
        //
        // `highPriorityGesture` is used because the context menu installed below
        // competes for the same click; without it the tap can be swallowed.
        .highPriorityGesture(TapGesture().onEnded { onSelect() })
        .contextMenu {
            Button("全窗口预览", action: onPreview)
            Button("设为桌面壁纸", action: onSetWallpaper)
            Button("下载", action: onDownload)
        }
        .onHover { hovering in
            withAnimation(animation) { isHovering = hovering }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "全窗口预览", onPreview)
        .accessibilityAction(named: "设为壁纸", onSetWallpaper)
        .accessibilityAction(named: "下载", onDownload)
    }

    // MARK: Thumbnail

    private var thumbnail: some View {
        ZStack {
            Components.Thumbnail(url: wallpaper.thumbnailURL, maxPixelSize: thumbnailPixels)

            // Hover/selection action overlay
            if isHovering || isSelected {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        actionButton(
                            systemImage: isDownloaded ? "checkmark.circle.fill" : "arrow.down.circle.fill",
                            help: isDownloaded ? "已下载" : "下载到「\(downloadFolderName)」",
                            busy: isDownloading,
                            enabled: !isDownloading,
                            action: onDownload
                        )
                        actionButton(
                            systemImage: "display",
                            help: "设为桌面壁纸",
                            busy: isApplying,
                            enabled: !isApplying,
                            action: onSetWallpaper
                        )
                        Spacer()
                        if let size = wallpaper.fileSize {
                            Text(ByteFormat.string(size))
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.35), in: Capsule())
                        }
                    }
                    .padding(8)
                }
                .transition(.opacity)
            }
        }
        .frame(height: Theme.Grid.imageHeight)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Grid.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Grid.cornerRadius)
                .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
        )
    }

    private func actionButton(
        systemImage: String,
        help: String,
        busy: Bool,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                if busy {
                    ProgressView().controlSize(.mini).scaleEffect(0.7)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Metadata

    private var metadata: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(wallpaper.resolutionLabel)
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if !wallpaper.colors.isEmpty {
                Components.ColorStrip(colors: wallpaper.colors, size: 9)
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 1)
    }

    // MARK: Helpers

    private var animation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.15)
    }

    /// Ask for enough pixels for the tile at 2× backing scale.
    private var thumbnailPixels: Int {
        Int(Theme.Grid.maxCardWidth * CGFloat(Theme.Metrics.thumbnailRetinaScale))
    }

    private var downloadFolderName: String {
        "下载目录"
    }

    private var accessibilityLabel: String {
        var parts = ["壁纸 \(wallpaper.resolutionLabel)"]
        if let category = wallpaper.category { parts.append(category) }
        if let size = wallpaper.fileSize { parts.append(ByteFormat.string(size)) }
        if isDownloaded { parts.append("已下载") }
        return parts.joined(separator: "，")
    }
}
