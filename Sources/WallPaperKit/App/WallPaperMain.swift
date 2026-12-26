import SwiftUI
import AppKit

/// SwiftUI application entry point.
///
/// Lives in the library (rather than the executable) so the whole UI can be
/// unit-tested without launching a window. The executable is a two-line shell
/// that calls `WallPaperMain.main()`.
public struct WallPaperMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = SettingsStore()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            BrowseView()
                .environment(settings)
                .frame(minWidth: 940, minHeight: 600)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("壁纸") {
                Button("刷新") {
                    NotificationCenter.default.post(name: .wallPaperReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)

                // Keyboard access matters for accessibility, and it gives the
                // primary actions a discoverable, precise trigger.
                Button("设为桌面壁纸") {
                    NotificationCenter.default.post(name: .wallPaperApplySelection, object: nil)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("全窗口预览") {
                    NotificationCenter.default.post(name: .wallPaperPreviewSelection, object: nil)
                }
                .keyboardShortcut("y", modifiers: [.command, .shift])

                Button("下载所选壁纸") {
                    NotificationCenter.default.post(name: .wallPaperDownloadSelection, object: nil)
                }
                .keyboardShortcut("d", modifiers: .command)

                // `SettingsLink` replaces the deprecated `showSettingsWindow:`
                // selector, which silently does nothing on macOS 14+.
                SettingsLink {
                    Text("设置…")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environment(settings)
                // Tag the window so closing it never has to guess by title.
                .background(SettingsWindowTagger())
        }
    }
}

public extension Notification.Name {
    static let wallPaperReload = Notification.Name("WallPaper.reload")
    static let wallPaperApplySelection = Notification.Name("WallPaper.applySelection")
    static let wallPaperDownloadSelection = Notification.Name("WallPaper.downloadSelection")
    static let wallPaperPreviewSelection = Notification.Name("WallPaper.previewSelection")
}

/// AppKit delegate: promotes the process to a regular foreground app (needed
/// when launched as a bare executable via `swift run`) and quits when the last
/// window closes.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let visible = NSApp.windows.filter { $0.isVisible }
        FileHandle.standardError.write(Data("WPLIFE shouldTerminateAfterLastWindowClosed visible=\(visible.count) windows=\(NSApp.windows.map { $0.title })\n".utf8))
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        FileHandle.standardError.write(Data("WPLIFE willTerminate windows=\(NSApp.windows.map { $0.title })\n".utf8))
    }
}
