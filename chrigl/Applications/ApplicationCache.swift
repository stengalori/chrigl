import Foundation

nonisolated struct CachedApplicationIndex: Sendable, Codable {
    let applications: [InstalledApplication]
    let savedAt: Date
}

/// Stores the application catalog so a cold launcher can show results while a scan runs.
final class ApplicationCache {
    private static let currentVersion = 1

    private let file: JSONFileStore<CachedApplicationIndex>

    init(fileURL: URL? = nil) {
        let url = fileURL ?? ApplicationSupportDirectory.defaultDirectoryURL()
            .appendingPathComponent("applications.json", isDirectory: false)
        self.file = JSONFileStore(fileURL: url, version: Self.currentVersion)
    }

    nonisolated func load() async -> CachedApplicationIndex? {
        await file.load()
    }

    nonisolated func save(_ applications: [InstalledApplication]) async throws {
        try await file.save(CachedApplicationIndex(applications: applications, savedAt: Date()))
    }
}
