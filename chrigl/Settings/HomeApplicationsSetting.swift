import Foundation
import Observation

/// The user's opt-in to let the launcher read `~/Applications`, which the App
/// Sandbox blocks by default. The access itself lives in
/// `HomeApplicationsAccessing`; this only exposes it to the settings UI.
@MainActor
@Observable
final class HomeApplicationsSetting {
    private(set) var isGranted = false

    private let access: any HomeApplicationsAccessing

    init(access: any HomeApplicationsAccessing = SystemHomeApplicationsAccess()) {
        self.access = access
    }

    /// Re-reads whether access was granted, so a change made elsewhere is seen.
    func load() async {
        isGranted = access.isGranted
    }

    /// Asks the user to grant access. Returns true when access is now granted.
    @discardableResult
    func grant() async -> Bool {
        let granted = await access.grant()
        isGranted = access.isGranted
        return granted
    }

    /// Resolves the granted folder for a scan, or nil when not granted.
    func resolveURL() -> URL? {
        access.resolveURL()
    }
}
