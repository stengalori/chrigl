import Foundation

/// The inputs that can change what the launcher shows for a query.
nonisolated struct LauncherQueryInput: Sendable {
    let query: String
    let applications: [InstalledApplication]
    let hasEnteredSettings: Bool
    let showsCard: Bool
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

    var copyPayload: String? {
        switch content {
        case let .calculation(value):
            value.copyText
        case let .conversion(value):
            value.copyText
        case .applications, .calculationFailure, .conversionFailure:
            nil
        }
    }

    static func resolve(
        _ input: LauncherQueryInput,
        using evaluators: LauncherQueryEvaluators
    ) -> LauncherPresentation {
        let settingsQuery = SettingsQuery.parse(input.query)
        if settingsQuery != .notSettings {
            return LauncherPresentation(
                content: .applications([]),
                list: LauncherListBuilder.settings(
                    matching: SettingsSearch.search(settingsQuery),
                    showsCard: input.showsCard
                )
            )
        }

        switch evaluators.conversions.evaluate(input.query) {
        case let .result(value):
            return LauncherPresentation(
                content: .conversion(value),
                list: LauncherList()
            )
        case let .failure(failure):
            return LauncherPresentation(
                content: .conversionFailure(failure),
                list: LauncherList()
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
                )
            )
        case let .result(value):
            return LauncherPresentation(
                content: .calculation(value),
                list: LauncherList()
            )
        case let .failure(failure):
            return LauncherPresentation(
                content: .calculationFailure(failure),
                list: LauncherList()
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
