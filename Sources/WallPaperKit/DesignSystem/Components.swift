import SwiftUI

/// Reusable presentational pieces shared across features.
enum Components {

    // MARK: - Async thumbnail

    /// A thumbnail that loads through `ThumbnailLoader` (deduplicated, cached,
    /// downsampled) instead of `AsyncImage`, which re-fetches on every re-render.
    struct Thumbnail: View {
        let url: URL
        var maxPixelSize: Int = 560
        var contentMode: ContentMode = .fill

        @State private var image: NSImage?
        @State private var failed = false

        var body: some View {
            ZStack {
                // Neutral placeholder holds the exact tile size, so the grid
                // never reflows while images stream in.
                Rectangle().fill(.quaternary)

                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                } else if failed {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 16))
                        Text("加载失败")
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipped()
            .task(id: url) { await load() }
        }

        private func load() async {
            if let cached = ThumbnailLoader.shared.cachedImage(for: url) {
                image = cached
                return
            }
            failed = false
            do {
                let loaded = try await ThumbnailLoader.shared.image(for: url, maxPixelSize: maxPixelSize)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) { image = loaded }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }

    // MARK: - Badges

    /// Small rounded label used for metadata such as resolution or category.
    struct Badge: View {
        let text: String
        var systemImage: String?
        var tint: Color = .secondary

        var body: some View {
            HStack(spacing: 3) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 9, weight: .semibold))
                }
                Text(text)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.12), in: Capsule())
        }
    }

    /// Colour swatch strip built from the source's dominant colours.
    struct ColorStrip: View {
        let colors: [String]
        var size: CGFloat = 12

        var body: some View {
            HStack(spacing: 3) {
                ForEach(Array(colors.prefix(5).enumerated()), id: \.offset) { _, hex in
                    if let color = ColorSwatch.color(from: hex) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color)
                            .frame(width: size, height: size)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                            )
                    }
                }
            }
        }
    }

    // MARK: - States

    /// Full-pane message for empty/error/loading states.
    struct StatusView: View {
        let systemImage: String
        let title: String
        var message: String?
        var actionTitle: String?
        var action: (() -> Void)?

        var body: some View {
            VStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.tertiary)
                    .symbolRenderingMode(.hierarchical)

                VStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                    if let message {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                    }
                }

                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(40)
        }
    }

    /// Inline error banner that does not steal the whole pane.
    struct ErrorBanner: View {
        let message: String
        var retry: (() -> Void)?
        var dismiss: (() -> Void)?

        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let retry {
                    Button("重试", action: retry).controlSize(.small)
                }
                if let dismiss {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("关闭")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(.orange.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        }
    }

    /// Skeleton tile matching the card footprint.
    struct SkeletonCard: View {
        var body: some View {
            VStack(alignment: .leading, spacing: Theme.Spacing.inline) {
                RoundedRectangle(cornerRadius: Theme.Grid.cornerRadius)
                    .fill(.quaternary)
                    .frame(height: Theme.Grid.imageHeight)
                HStack {
                    RoundedRectangle(cornerRadius: 3).fill(.quaternary).frame(width: 74, height: 9)
                    Spacer()
                    RoundedRectangle(cornerRadius: 3).fill(.quaternary).frame(width: 42, height: 9)
                }
            }
            .padding(Theme.Spacing.cardPadding)
            .redacted(reason: .placeholder)
        }
    }

    // MARK: - Buttons

    /// Icon button with a required tooltip (accessibility: never icon-only
    /// without a label).
    struct IconButton: View {
        let systemImage: String
        let help: String
        var isEnabled: Bool = true
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!isEnabled)
            .help(help)
            .accessibilityLabel(help)
        }
    }
}

/// Card-style container used by the grid and the detail pane.
struct PanelBackground: ViewModifier {
    var isSelected: Bool
    var cornerRadius: CGFloat = Theme.Grid.cornerRadius + 4

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.background.secondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        isSelected ? Color.wallpaperAccent : Color.primary.opacity(0.07),
                        lineWidth: isSelected ? Theme.Metrics.selectionBorder : 1
                    )
            )
            .shadow(
                color: .black.opacity(isSelected ? 0.16 : 0.05),
                radius: isSelected ? 12 : 4,
                y: isSelected ? 4 : 1
            )
    }
}

extension View {
    func panelBackground(isSelected: Bool = false, cornerRadius: CGFloat = Theme.Grid.cornerRadius + 4) -> some View {
        modifier(PanelBackground(isSelected: isSelected, cornerRadius: cornerRadius))
    }
}

/// Human-readable byte count.
enum ByteFormat {
    static func string(_ bytes: Int?) -> String {
        guard let bytes, bytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
