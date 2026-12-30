import Foundation

/// A small, versioned JSON file. Missing, corrupt, and wrong-version files all
/// read as `nil`, so callers fall back to defaults; saving writes atomically
/// with sorted keys.
actor JSONFileStore<Payload: Codable & Sendable> {
    private struct Envelope: Codable {
        let version: Int
        let payload: Payload
    }

    private let fileURL: URL
    private let version: Int

    init(fileURL: URL, version: Int) {
        self.fileURL = fileURL
        self.version = version
    }

    func load() -> Payload? {
        guard let data = try? Data(contentsOf: fileURL),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.version == version
        else {
            return nil
        }
        return envelope.payload
    }

    func save(_ payload: Payload) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Envelope(version: version, payload: payload))
        try data.write(to: fileURL, options: .atomic)
    }
}

nonisolated enum ApplicationSupportDirectory {
    static func defaultDirectoryURL() -> URL {
        let fileManager = FileManager.default
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base.appendingPathComponent("chrigl", isDirectory: true)
    }
}
