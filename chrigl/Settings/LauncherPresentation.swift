import Foundation

/// The inputs that can change what the launcher shows for a query.
nonisolated struct LauncherQueryInput: Sendable {
    let query: String
    let applications: [InstalledApplication]
    let hasEnteredSettings: Bool
    let showsCard: Bool
    let showsHomeApplications: Bool

    init(
        query: String,
        applications: [InstalledApplication],
        hasEnteredSettings: Bool,
        showsCard: Bool,
        showsHomeApplications: Bool = true
    ) {
        self.query = query
        self.applications = applications
        self.hasEnteredSettings = hasEnteredSettings
        self.showsCard = showsCard
        self.showsHomeApplications = showsHomeApplications
    }
}

/// The pure engines that decide whether a query is a conversion, a calculation,
/// or ordinary application search.
nonisolated struct LauncherQueryEvaluators: Sendable {
    let conversions: ConversionEngine
    let calculations: CalculationEngine

    init(conversions: ConversionEngine = ConversionEngine(), calculations: CalculationEngine = CalculationEngine()) {
        self.conversions = conversions
        self.calculations = calculations
    }
}

/// Pure routing of a query into the launcher's mutually exclusive content and
/// the selectable list shown under it. Kept free of SwiftUI so precedence
/// rules — especially the settings namespace — can be unit-tested.
nonisolated struct LauncherPresentation: Equatable, Sendable {
    let content: LauncherContent
    let list: LauncherList
    let copyPayload: String?

    static func resolve(
        _ input: LauncherQueryInput,
        using evaluators: LauncherQueryEvaluators
    ) -> LauncherPresentation {
        let settingsQuery = SettingsQuery.parse(input.query)
        if settingsQuery != .notSettings {
            return LauncherPresentation(
                content: .applications([]),
                list: LauncherListBuilder.settings(
                    matching: SettingsSearch.search(
                        settingsQuery,
                        showsHomeApplications: input.showsHomeApplications
                    ),
                    showsCard: input.showsCard
                ),
                copyPayload: nil
            )
        }

        switch evaluators.conversions.evaluate(input.query) {
        case let .result(value):
            return LauncherPresentation(
                content: .conversion(value),
                list: LauncherList(),
                copyPayload: value.copyText
            )
        case let .failure(failure):
            return LauncherPresentation(
                content: .conversionFailure(failure),
                list: LauncherList(),
                copyPayload: nil
            )
        case .notConversion:
            break
        }

        switch evaluators.calculations.evaluate(input.query) {
        case .notCalculation:
            return LauncherPresentation(
                content: .applications(input.applications),
                list: LauncherListBuilder.idle(
                    query: input.query,
                    applications: input.applications,
                    hasEnteredSettings: input.hasEnteredSettings
                ),
                copyPayload: nil
            )
        case let .result(value):
            return LauncherPresentation(
                content: .calculation(value),
                list: LauncherList(),
                copyPayload: value.copyText
            )
        case let .failure(failure):
            return LauncherPresentation(
                content: .calculationFailure(failure),
                list: LauncherList(),
                copyPayload: nil
            )
        }
    }
}

/// What Escape should do for the current query: clear the search while there
/// is text, dismiss the launcher once the search is empty.
nonisolated enum LauncherEscape {
    enum Effect: Equatable, Sendable {
        case clear
        case dismiss
    }

    static func effect(for query: String) -> Effect {
        query.isEmpty ? .dismiss : .clear
    }
}
