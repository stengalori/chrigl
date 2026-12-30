import Foundation

/// The single entry point used by the launcher.
nonisolated struct CalculationEngine: Sendable {
    static let maximumInputLength = 512

    let features: MathFeatureSet
    let locale: CalculationLocale
    private let formatter: CalculationNumberFormatter

    init(
        features: MathFeatureSet = .standard,
        locale: CalculationLocale = .current
    ) {
        self.features = features
        self.locale = locale
        self.formatter = CalculationNumberFormatter(locale: locale)
    }

    func evaluate(_ input: String) -> CalculationOutcome {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maximumInputLength else {
            return .notCalculation
        }

        var expressionText = trimmed
        var hasTrailingEquals = false
        if expressionText.hasSuffix("=") {
            hasTrailingEquals = true
            expressionText.removeLast()
            expressionText = expressionText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !expressionText.isEmpty else { return .notCalculation }

        let parsed = MathPipeline.parse(expressionText, features: features, locale: locale)
        guard case let .expression(expression, tokens) = parsed else {
            return .notCalculation
        }

        let hasStructuralSignal = tokens.contains { token in
            switch token.kind {
            case .operatorSymbol, .leftParen, .rightParen, .argumentSeparator:
                return true
            default:
                return false
            }
        }
        guard hasTrailingEquals || hasStructuralSignal || !expression.isBareValue else {
            return .notCalculation
        }

        switch MathEvaluator.evaluate(expression) {
        case let .success(value):
            return .result(formatter.format(value))
        case let .failure(failure):
            return .failure(failure)
        }
    }
}
