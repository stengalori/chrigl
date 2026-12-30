import Foundation

/// Everything persisted in the launcher's settings file.
nonisolated struct StoredSettings: Equatable, Sendable, Codable {
    let loginChoice: LoginChoice
    let hasEnteredSettings: Bool
}

/// Persists the launcher's settings choices, separately from the app index.
final class SettingsStore {
    private static let currentVersion = 2

    private let file: JSONFileStore<StoredSettings>

    init(fileURL: URL? = nil) {
        let url = fileURL ?? ApplicationSupportDirectory.defaultDirectoryURL()
            .appendingPathComponent("settings.json", isDirectory: false)
        self.file = JSONFileStore(fileURL: url, version: Self.currentVersion)
    }

    nonisolated func load() async -> StoredSettings {
        await file.load() ?? StoredSettings(loginChoice: .undecided, hasEnteredSettings: false)
    }

    nonisolated func save(_ settings: StoredSettings) async throws {
        try await file.save(settings)
    }
}
