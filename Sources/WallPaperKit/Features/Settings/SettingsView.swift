import SwiftUI
import AppKit

/// Preferences window.
struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var keyDraft = ""
    @State private var showKey = false
    @State private var keySavedNote = false
    @State private var pathError: String?

    var body: some View {
        @Bindable var settings = settings

        TabView {
            generalTab(settings)
                .tabItem { Label("通用", systemImage: "gearshape") }

            downloadTab(settings)
                .tabItem { Label("下载", systemImage: "arrow.down.circle") }

            accountTab(settings)
                .tabItem { Label("账号", systemImage: "key") }

            aboutTab
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        // A visible dismiss control: the Settings scene is a real window, so it
        // has a title-bar close button, but a 「完成」 button makes the exit
        // obvious and works for people who never reach for ⌘W.
        // ⌘W and Esc both close settings. SwiftUI's Settings scene does not
        // map ⌘W to its own window, so the shortcut is handled here while the
        // settings window is on screen.
        .background {
            SettingsShortcutHandler()
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("完成") { SettingsWindow.close() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .padding(.top, 4)
        }
        .frame(width: 540, height: 430)
    }

    // MARK: General

    private func generalTab(_ settings: SettingsStore) -> some View {
        @Bindable var settings = settings

        return Form {
            Section("壁纸显示") {
                Picker("缩放方式", selection: $settings.scaling) {
                    ForEach(WallpaperScaling.allCases) { scaling in
                        Text(scaling.displayName).tag(scaling)
                    }
                }

                Picker("应用到", selection: $settings.multiScreenBehaviour) {
                    ForEach(MultiScreenBehaviour.allCases) { behaviour in
                        Text(behaviour.displayName).tag(behaviour)
                    }
                }
            }

            Section("默认筛选") {
                Picker("默认排序", selection: $settings.defaultSorting) {
                    ForEach([SearchRequest.Sorting.topList, .dateAdded, .views, .favorites, .random]) { sorting in
                        Text(sorting.displayName).tag(sorting)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: Download

    private func downloadTab(_ settings: SettingsStore) -> some View {
        @Bindable var settings = settings

        return Form {
            Section("下载位置") {
                HStack(spacing: 8) {
                    Text(settings.downloadDirectory.path)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help(settings.downloadDirectory.path)

                    Spacer()

                    Button("选择…") { chooseDirectory(settings) }
                        .controlSize(.small)

                    Button("打开") {
                        NSWorkspace.shared.open(settings.downloadDirectory)
                    }
                    .controlSize(.small)
                }

                if let pathError {
                    Text(pathError)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                Button("恢复默认位置") {
                    settings.downloadDirectory = SettingsStore.defaultDownloadDirectory
                    pathError = nil
                }
                .controlSize(.small)
            }

            Section("行为") {
                Toggle("下载后自动设为壁纸", isOn: $settings.autoSetAfterDownload)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: Account

    private func accountTab(_ settings: SettingsStore) -> some View {
        Form {
            Section("Wallhaven") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Group {
                            if showKey {
                                TextField("API Key", text: $keyDraft)
                            } else {
                                SecureField("API Key", text: $keyDraft)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11).monospaced())

                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .help(showKey ? "隐藏" : "显示")
                    }

                    HStack(spacing: 8) {
                        Button("保存") { saveKey(settings) }
                            .controlSize(.small)
                            // Never let "保存" wipe an existing key by accident:
                            // clearing is an explicit, separately labelled action.
                            // (A stray empty save once silently removed the key,
                            // which then made NSFW results disappear.)
                            .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if settings.hasStoredAPIKey {
                            Button("清除") {
                                keyDraft = ""
                                settings.wallhavenAPIKey = ""
                                keySavedNote = true
                            }
                            .controlSize(.small)
                            .help("删除已保存的 API Key")
                        }

                        if keySavedNote {
                            Label("已保存", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.green)
                        }
                    }

                    Text("用于获取成人内容与提高请求配额。Key 保存在配置文件里（不是钥匙串，不会弹权限框），文件权限为仅本人可读。可在 wallhaven.cc 的账号设置页生成。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 9))
                        Text(settings.configFilePath)
                            .font(.system(size: 9.5).monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button("在访达中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting(
                                [URL(fileURLWithPath: settings.configFilePath)]
                            )
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 9.5))
                        .controlSize(.mini)
                    }
                    .foregroundStyle(.tertiary)
                    .help(settings.configFilePath)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            // The key comes straight from the config file, so the field always
            // reflects what a request will actually use — no cached flag to lie.
            if keyDraft.isEmpty { keyDraft = settings.wallhavenAPIKey }
        }
    }

    // MARK: About

    private var aboutTab: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color.wallpaperAccent)
            Text("WallPaper")
                .font(.system(size: 17, weight: .semibold))
            Text("版本 1.0")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("壁纸来源可插拔，当前内置 Wallhaven。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(30)
    }

    // MARK: Actions

    private func saveKey(_ settings: SettingsStore) {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Defence in depth: an empty field must never erase a stored key. The
        // explicit 清除 button clears the field before calling this, and is the
        // only path that is allowed to remove a key.
        guard !trimmed.isEmpty else {
            pathError = nil
            keySavedNote = false
            return
        }
        settings.wallhavenAPIKey = trimmed
        keySavedNote = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            keySavedNote = false
        }
    }

    private func chooseDirectory(_ settings: SettingsStore) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择"
        panel.message = "选择壁纸下载位置"
        panel.directoryURL = settings.downloadDirectory

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let previous = settings.downloadDirectory
        settings.downloadDirectory = url
        do {
            try settings.ensureDownloadDirectory()
            pathError = nil
        } catch {
            settings.downloadDirectory = previous
            pathError = BrowseViewModel.message(for: error)
        }
    }
}


/// Identifies and closes the Settings window.
///
/// The Settings scene exposes no `dismiss` action, so the window is closed via
/// AppKit. It is identified by an explicit identifier set in
/// `SettingsWindowTagger`, with the tab titles only as a fallback. This matters:
/// an earlier version closed "the frontmost non-main window", which closed the
/// user's browse window instead of Settings.
enum SettingsWindow {
    static let identifier = "WallPaper.SettingsWindow"

    /// Window titles equal the selected tab (localized).
    private static let titleFallback: Set<String> = [
        "通用", "下载", "账号", "关于",
        "General", "Downloads", "Account", "About",
    ]

    static func close() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && isSettings($0) }) else {
            return
        }
        window.performClose(nil)
    }

    static func isSettings(_ window: NSWindow) -> Bool {
        isSettings(identifier: window.identifier?.rawValue, title: window.title)
    }

    /// Pure predicate so the rule can be unit tested without AppKit windows.
    static func isSettings(identifier: String?, title: String) -> Bool {
        if identifier == Self.identifier { return true }
        return titleFallback.contains(title)
    }
}

/// Marks the hosting `NSWindow` as the settings window.
///
/// Setting an explicit identifier is more reliable than matching a localized
/// title, and keeps `SettingsWindow.close()` from ever touching another window.
struct SettingsWindowTagger: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                window.identifier = NSUserInterfaceItemIdentifier("WallPaper.SettingsWindow")
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window, window.identifier == nil {
            window.identifier = NSUserInterfaceItemIdentifier("WallPaper.SettingsWindow")
        }
    }
}

/// Provides Esc / ⌘W dismissal for the Settings window.
///
/// SwiftUI's `Settings` scene does not wire ⌘W to its window, so without this
/// the shortcut appears to do nothing while settings is focused.
struct SettingsShortcutHandler: View {
    var body: some View {
        Group {
            Button("") { SettingsWindow.close() }
                .keyboardShortcut("w", modifiers: .command)
            Button("") { SettingsWindow.close() }
                .keyboardShortcut(.cancelAction)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
}
