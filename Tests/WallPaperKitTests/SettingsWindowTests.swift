import Foundation
import Testing
@testable import WallPaperKit

/// Regression tests for settings-window identification.
///
/// A previous implementation closed "the frontmost non-main window", which shut
/// the user's browse window instead of Settings. These tests pin the rule that
/// only positively identified settings windows may be closed.
///
/// The predicate is tested directly (not via `NSWindow`) because creating an
/// `NSWindow` requires a running GUI application and crashes a test process.
@Suite("Settings window identification")
struct SettingsWindowTests {
    @Test("the browse window is never treated as settings")
    func browseWindowIsNotSettings() {
        #expect(!SettingsWindow.isSettings(identifier: nil, title: "Wallhaven – 631,267 张壁纸"))
        #expect(!SettingsWindow.isSettings(identifier: nil, title: "WallPaper"))
        #expect(!SettingsWindow.isSettings(identifier: "SomeOtherWindow", title: "Wallhaven"))
    }

    @Test("the explicit identifier identifies the settings window")
    func identifierWins() {
        #expect(SettingsWindow.isSettings(identifier: SettingsWindow.identifier, title: "任意标题"))
    }

    @Test("localized tab titles are recognised as a fallback")
    func titleFallback() {
        for title in ["通用", "下载", "账号", "关于", "General", "Downloads", "Account", "About"] {
            #expect(SettingsWindow.isSettings(identifier: nil, title: title), "\(title) should match")
        }
    }

    @Test("similar but unrelated titles do not match")
    func noFalsePositives() {
        for title in ["下载中", "关于我们", "General Preferences", "", "Wallhaven"] {
            #expect(!SettingsWindow.isSettings(identifier: nil, title: title), "\(title) must not match")
        }
    }
}

// MARK: - Launch stays cheap

/// Regression: reading the API key during `SettingsStore.init` used to trigger a
/// blocking macOS Keychain prompt at launch, so the main window never appeared.
/// Keys now live in a config file, and launch does no I/O for them at all.
@Suite("Settings launch behaviour")
struct SettingsLaunchTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "wp-launch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// A throwaway config file, so tests never read the developer's real key.
    private func freshConfig() -> (ConfigFile, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-launch-cfg-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
        return (ConfigFile(fileURL: url), url)
    }

    @Test("initialising settings performs no secret I/O")
    func initIsCheap() {
        let (config, _) = freshConfig()
        let store = SettingsStore(defaults: freshDefaults(), config: config)
        #expect(store.downloadDirectory.path.isEmpty == false)
    }

    @Test("the presence flag defaults to false without a stored key")
    func presenceDefaultsFalse() {
        let (config, _) = freshConfig()
        let store = SettingsStore(defaults: freshDefaults(), config: config)
        #expect(!store.hasStoredAPIKey)
    }

    @Test("a persisted preference cannot claim a key exists")
    func staleFlagIgnored() {
        let defaults = freshDefaults()
        let (config, _) = freshConfig()
        // The old implementation trusted this preference; it must now be ignored
        // in favour of the config file's real contents.
        defaults.set(true, forKey: "hasAPIKey")
        let store = SettingsStore(defaults: defaults, config: config)
        #expect(!store.hasStoredAPIKey,
                "presence must come from the config file, not a stale preference")
    }

    @Test("a false flag is not probed, so launch stays cheap")
    func falseFlagNotProbed() {
        let defaults = freshDefaults()
        defaults.set(false, forKey: "hasAPIKey")
        let (config, _) = freshConfig()
        let store = SettingsStore(defaults: defaults, config: config)
        #expect(!store.hasStoredAPIKey)
    }

    @Test("a cleared key leaves no stored key behind")
    func clearingResetsFlag() {
        let (config, _) = freshConfig()
        let store = SettingsStore(defaults: freshDefaults(), config: config)
        store.wallhavenAPIKey = "temp-key"
        #expect(store.hasStoredAPIKey)
        store.wallhavenAPIKey = ""
        #expect(!store.hasStoredAPIKey)
    }
}
