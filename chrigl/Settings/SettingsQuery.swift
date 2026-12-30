import Foundation

/// A query that addresses the launcher's settings namespace.
///
/// Only a *leading* `/` selects settings, so a division expression such as
/// `10/2` never reaches this namespace and a bare `/` stays a settings query
/// instead of reaching the calculation engine as a division failure.
nonisolated enum SettingsQuery: Equatable, Sendable {
    case notSettings
    case all
    case filter(String)

    static func parse(_ raw: String) -> SettingsQuery {
        guard raw.hasPrefix("/") else { return .notSettings }

        let term = raw.dropFirst().trimmingCharacters(in: .whitespaces)
        return term.isEmpty ? .all : .filter(String(term))
    }
}

/// Pure filtering of the settings catalogue for a `/` query.
nonisolated enum SettingsSearch {
    /// - Parameter showsHomeApplications: whether the `~/Applications` access
    ///   row is offered. It is hidden once access has been granted.
    static func search(
        _ query: SettingsQuery,
        showsHomeApplications: Bool = true
    ) -> [SettingsCommand] {
        let commands = SettingsCommand.allCases.filter { command in
            command != .homeApplications || showsHomeApplications
        }

        switch query {
        case .notSettings:
            return []
        case .all:
            return commands
        case let .filter(term):
            let normalized = ApplicationSearch.normalizedText(term)
            guard !normalized.isEmpty else { return commands }
            return commands.filter { command in
                searchableTerms(for: command).contains { term in
                    term.hasPrefix(normalized) || term.contains(normalized)
                }
            }
        }
    }

    private static func searchableTerms(for command: SettingsCommand) -> [String] {
        ([command.title, command.queryName] + command.keywords)
            .map(ApplicationSearch.normalizedText)
    }
}
