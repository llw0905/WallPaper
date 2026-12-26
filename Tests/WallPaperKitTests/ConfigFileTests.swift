import Foundation
import Testing
@testable import WallPaperKit

/// API keys live in a JSON config file rather than the Keychain.
///
/// The Keychain's first-access prompt blocked app launch, and a separately
/// cached "has key" flag drifted from reality — which silently dropped NSFW
/// results (44 returned instead of 800+) with no warning. File-backed storage
/// has one source of truth and no prompt.
@Suite("Config file API keys")
struct ConfigFileTests {
    /// A unique file per test so the real config is never touched.
    private func freshConfig() -> (ConfigFile, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-config-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
        return (ConfigFile(fileURL: url), url)
    }

    @Test("a missing file yields no key and does not throw")
    func missingFile() {
        let (config, _) = freshConfig()
        #expect(config.apiKey(for: "wallhaven") == nil)
        #expect(!config.contains("wallhaven"))
    }

    @Test("storing a key writes it and reads it back")
    func roundTrip() throws {
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(config.setAPIKey("my-key", for: "wallhaven"))
        #expect(config.apiKey(for: "wallhaven") == "my-key")
        #expect(config.contains("wallhaven"))

        // The value must reach disk, not just the in-memory mirror.
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(ConfigFile.Contents.self, from: data)
        #expect(decoded.apiKeys["wallhaven"] == "my-key")
    }

    @Test("a fresh instance reads what another instance wrote")
    func persistsAcrossInstances() throws {
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(config.setAPIKey("shared", for: "wallhaven"))
        let reopened = ConfigFile(fileURL: url)
        #expect(reopened.apiKey(for: "wallhaven") == "shared",
                "keys must survive a relaunch: no volatile state")
    }

    @Test("the file is created with owner-only permissions")
    func privatePermissions() throws {
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(config.setAPIKey("secret", for: "wallhaven"))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        #expect(permissions == 0o600, "a secret file must not be group/world readable; got \(String(permissions ?? -1, radix: 8))")
    }

    @Test("clearing removes the key from disk")
    func clearing() throws {
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(config.setAPIKey("temp", for: "wallhaven"))
        #expect(config.setAPIKey(nil, for: "wallhaven"))
        #expect(!config.contains("wallhaven"))

        let reopened = ConfigFile(fileURL: url)
        #expect(reopened.apiKey(for: "wallhaven") == nil, "the removal must be persisted")
    }

    @Test("blank and whitespace-only keys are treated as absent")
    func blankKeys() {
        let (config, _) = freshConfig()
        #expect(config.setAPIKey("   ", for: "wallhaven"))
        #expect(!config.contains("wallhaven"), "whitespace is not a usable key")
        #expect(config.apiKey(for: "wallhaven") == nil)
    }

    @Test("keys are trimmed on save")
    func trimsKey() {
        let (config, _) = freshConfig()
        #expect(config.setAPIKey("  abc123  ", for: "wallhaven"))
        #expect(config.apiKey(for: "wallhaven") == "abc123", "a pasted key often has padding")
    }

    @Test("different sources have independent keys")
    func multipleSources() {
        let (config, _) = freshConfig()
        #expect(config.setAPIKey("k1", for: "wallhaven"))
        #expect(config.setAPIKey("k2", for: "unsplash"))
        #expect(config.apiKey(for: "wallhaven") == "k1")
        #expect(config.apiKey(for: "unsplash") == "k2")
    }

    @Test("a corrupt file does not break saving")
    func corruptFileRecovers() throws {
        let (_, url) = freshConfig()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("{ this is not json".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let config = ConfigFile(fileURL: url)
        // Reading degrades gracefully…
        #expect(config.apiKey(for: "wallhaven") == nil)
        // …and the next save repairs the file instead of failing forever.
        #expect(config.setAPIKey("fresh", for: "wallhaven"))
        #expect(ConfigFile(fileURL: url).apiKey(for: "wallhaven") == "fresh")
    }

    @Test("settings expose the key and its file path")
    func settingsIntegration() {
        let suite = "wp-config-settings-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        // Use an isolated config so the assertion is about behaviour, not about
        // whatever key happens to be stored on this machine.
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let settings = SettingsStore(defaults: defaults, config: config)
        #expect(!settings.hasStoredAPIKey)
        settings.wallhavenAPIKey = "abc123"
        #expect(settings.hasStoredAPIKey)
        #expect(settings.configFilePath.hasSuffix("config.json"))
    }
}

// MARK: - Accidental deletion guard

/// A blank save must never erase a stored key: doing so made NSFW results
/// silently vanish (the query then returned 44 instead of 900).
@Suite("Key deletion is explicit")
struct KeyDeletionGuardTests {
    private func freshConfig() -> (ConfigFile, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-guard-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
        return (ConfigFile(fileURL: url), url)
    }

    @Test("storing then storing nil is the only way to remove a key")
    func explicitRemovalOnly() {
        let (config, url) = freshConfig()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(config.setAPIKey("keep-me", for: "wallhaven"))
        // Re-saving the same value must not disturb it.
        #expect(config.setAPIKey("keep-me", for: "wallhaven"))
        #expect(config.apiKey(for: "wallhaven") == "keep-me")

        // Only an explicit clear removes it.
        #expect(config.setAPIKey(nil, for: "wallhaven"))
        #expect(config.apiKey(for: "wallhaven") == nil)
    }

    @Test("a failed write does not report success")
    func failedWriteNotSilent() {
        // Point at a path whose parent cannot be created (inside a file).
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-blocker-\(UUID().uuidString)")
        try? Data("x".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }

        let config = ConfigFile(fileURL: blocker.appendingPathComponent("config.json"))
        #expect(!config.setAPIKey("value", for: "wallhaven"), "an impossible write must report failure")
    }
}
