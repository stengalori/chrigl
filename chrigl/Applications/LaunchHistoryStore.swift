import Foundation

/// Persists launch counts and recency separately from the rebuildable application index.
final class LaunchHistoryStore {
    private static let currentVersion = 1

    private let file: JSONFileStore<[String: LaunchHistoryEntry]>

    init(fileURL: URL? = nil) {
        let url = fileURL ?? ApplicationSupportDirectory.defaultDirectoryURL()
            .appendingPathComponent("launch-history.json", isDirectory: false)
        self.file = JSONFileStore(fileURL: url, version: Self.currentVersion)
    }

    nonisolated func load() async -> [String: LaunchHistoryEntry] {
        await file.load() ?? [:]
    }

    nonisolated func save(_ history: [String: LaunchHistoryEntry]) async throws {
        try await file.save(history)
    }
}
