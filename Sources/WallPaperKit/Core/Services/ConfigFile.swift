import Foundation

/// Persists API keys in a plain JSON config file instead of the Keychain.
///
/// Why a file: the Keychain prompts on first access ("WallPaper wants to use
/// your confidential information…"), and that prompt blocked app launch and made
/// the stored key's state unreliable (a cached "has key" flag could disagree with
/// reality, silently dropping NSFW results). A file has no prompt, is inspectable,
/// easy to back up, and works identically under `swift run` and a signed bundle.
///
/// Location: `~/Library/Application Support/WallPaper/config.json`
/// Example:
/// ```json
/// { "apiKeys": { "wallhaven": "your-key-here" } }
/// ```
/// The file is created with `0600` permissions so it stays private to the user.
final class ConfigFile: @unchecked Sendable {
    static let shared = ConfigFile()

    /// JSON shape on disk. Unknown keys are preserved on write.
    struct Contents: Codable {
        var apiKeys: [String: String]

        init(apiKeys: [String: String] = [:]) {
            self.apiKeys = apiKeys
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            apiKeys = (try? container.decodeIfPresent([String: String].self, forKey: .apiKeys)) ?? [:]
        }
    }

    private let fileURL: URL
    private let lock = NSLock()
    /// In-memory mirror so reads never hit disk repeatedly during rendering.
    private var cache: Contents?

    /// - Parameter fileURL: override for tests; defaults to Application Support.
    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultURL
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("WallPaper", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    /// The API key for a source id, or nil when absent/blank.
    func apiKey(for sourceID: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let value = loaded().apiKeys[sourceID]?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// Whether a non-blank key is configured for the source.
    func contains(_ sourceID: String) -> Bool {
        apiKey(for: sourceID) != nil
    }

    /// Stores (or removes, for nil/blank) a key. Returns whether it took effect.
    @discardableResult
    func setAPIKey(_ value: String?, for sourceID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        var contents = loaded()
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            contents.apiKeys.removeValue(forKey: sourceID)
        } else {
            contents.apiKeys[sourceID] = trimmed
        }
        // Only report success once the write reached disk.
        guard write(contents) else { return false }
        cache = contents
        return true
    }

    /// Absolute path, shown in Settings so the user can find the file.
    var path: String { fileURL.path }

    // MARK: - Disk

    /// Reads from disk, tolerating a missing/corrupt/legacy file.
    private func loaded() -> Contents {
        if let cache { return cache }

        guard let data = try? Data(contentsOf: fileURL) else {
            cache = Contents()
            return Contents()
        }
        // Ignore a corrupt file rather than failing every key lookup. The next
        // write replaces it, so the user is never stuck without a way to save.
        let decoded = (try? JSONDecoder().decode(Contents.self, from: data)) ?? Contents()
        cache = decoded
        return decoded
    }

    private func write(_ contents: Contents) -> Bool {
        let manager = FileManager.default
        let directory = fileURL.deletingLastPathComponent()

        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(contents)

            // Atomic write avoids a truncated config if the process dies mid-write.
            try data.write(to: fileURL, options: .atomic)

            // Restrict to the owning user: the file holds a secret.
            try? manager.setAttributes(
                [.posixPermissions: NSNumber(value: 0o600)],
                ofItemAtPath: fileURL.path
            )
            return true
        } catch {
            return false
        }
    }

    /// Drops the in-memory mirror; the next read re-loads from disk.
    func invalidateCache() {
        lock.lock()
        defer { lock.unlock() }
        cache = nil
    }
}
