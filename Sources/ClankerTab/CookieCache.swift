import Foundation

/// File-backed cache for the claude.ai sessionKey we extracted from the browser.
/// Avoids re-prompting for Helium Keychain access on every refresh / rebuild.
/// Stored in our own Application Support dir (user-private). The cookie is also
/// already present in the browser's keychain — same trust boundary.
enum CookieCache {
    private static var fileURL: URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("ClankerTab", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("session.txt")
    }

    private struct Entry: Codable {
        let sessionKey: String
        let sourceBrowser: String
        let storedAt: Date
    }

    static func load() -> (value: String, sourceBrowser: String)? {
        guard let data = try? Data(contentsOf: fileURL),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else {
            return nil
        }
        return (entry.sessionKey, entry.sourceBrowser)
    }

    static func store(_ value: String, sourceBrowser: String) {
        let entry = Entry(sessionKey: value, sourceBrowser: sourceBrowser, storedAt: Date())
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: fileURL, options: [.atomic])
        // Tighten perms: owner read/write only.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: fileURL.path)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
