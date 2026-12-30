import AppKit
import Foundation

/// Grants and remembers read access to the user's `~/Applications` folder.
///
/// App Sandbox does not let an app read the user's Applications folder without
/// an explicit grant. The grant is obtained through a folder chooser and kept
/// as a security-scoped bookmark, so later launches can read the folder with
/// no further prompts.
@MainActor
protocol HomeApplicationsAccessing {
    var isGranted: Bool { get }
    /// Shows the folder chooser for `~/Applications`. Returns true once the
    /// user has granted access.
    func grant() async -> Bool
    /// Resolves the stored bookmark to a security-scoped URL, or nil when not
    /// granted. The caller must call `startAccessingSecurityScopedResource()`
    /// before reading and `stopAccessingSecurityScopedResource()` afterwards.
    func resolveURL() -> URL?
}

@MainActor
final class SystemHomeApplicationsAccess: HomeApplicationsAccessing {
    private static let bookmarkKey = "homeApplicationsBookmark"

    private let defaults: UserDefaults
    private let homeDirectory: () -> URL?

    nonisolated init(
        defaults: UserDefaults = .standard,
        homeDirectory: @escaping @Sendable () -> URL? = ApplicationScanner.userHomeDirectory
    ) {
        self.defaults = defaults
        self.homeDirectory = homeDirectory
    }

    /// The folder the chooser opens at: the user's real `~/Applications` when
    /// it exists, otherwise the home folder.
    private var userApplicationsFolder: URL? {
        guard let home = homeDirectory() else { return nil }
        let applications = home.appendingPathComponent("Applications", isDirectory: true)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: applications.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return applications
        }
        return home
    }

    var isGranted: Bool {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return false }
        return (try? resolve(data)) != nil
    }

    func grant() async -> Bool {
        guard let folder = userApplicationsFolder else { return false }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.prompt = "Grant Access"
        panel.message = "Choose your Applications folder so chrigl can find apps installed there."

        guard panel.runModal() == .OK, let chosenURL = panel.url else { return false }
        return storeBookmark(for: chosenURL)
    }

    func resolveURL() -> URL? {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return nil }
        return try? resolve(data)
    }

    private func storeBookmark(for url: URL) -> Bool {
        do {
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            return true
        } catch {
            return false
        }
    }

    private func resolve(_ data: Data) throws -> URL {
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        if isStale {
            // Re-create the bookmark from the resolved URL so the next launch
            // does not fail to resolve a stale one.
            let refreshed = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(refreshed, forKey: Self.bookmarkKey)
        }
        return url
    }
}
