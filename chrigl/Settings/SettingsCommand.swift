import Foundation

/// The catalogue of launcher settings. Data-driven so that adding a setting is
/// a new case plus its presentation, never a change to the settings engine.
nonisolated enum SettingsCommand: String, CaseIterable, Sendable, Identifiable {
    case launchAtLogin

    var id: Self { self }

    var title: String {
        switch self {
        case .launchAtLogin:
            "Launch at Login"
        }
    }

    /// Extra terms the `/` filter matches besides the title.
    var keywords: [String] {
        switch self {
        case .launchAtLogin:
            ["login", "startup", "start", "auto"]
        }
    }

    /// The raw query that names this command directly, e.g. `launch`.
    var queryName: String {
        switch self {
        case .launchAtLogin:
            "launch"
        }
    }
}
