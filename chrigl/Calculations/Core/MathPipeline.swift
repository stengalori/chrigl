import Foundation

/// The result of evaluating an expression without deciding whether it counts
/// as a calculation or a conversion magnitude.
nonisolated enum MathEvaluationOutcome: Equatable, Sendable {
    /// The text is not a syntactically valid expression at all.
    case notExpression
    case value(Double)
    case failure(CalculationFailure)
}

/// Shared lex → parse → evaluate pipeline used by both the calculator and the
/// conversion engine. Mode detection (bare numbers, trailing `=`) stays in
/// `CalculationEngine`; this is only the mechanical part.
nonisolated enum MathPipeline {
    static func evaluate(
        _ text: String,
        features: MathFeatureSet,
        locale: CalculationLocale
    ) -> MathEvaluationOutcome {
        switch parse(text, features: features, locale: locale) {
        case .notExpression:
            return .notExpression
        case let .expression(expression, _):
            switch MathEvaluator.evaluate(expression) {
            case let .success(value):
                return .value(value)
            case let .failure(failure):
                return .failure(failure)
            }
        }
    }

    /// Lexes and parses `text`, keeping the tokens so callers can inspect the
    /// expression for mode signals (for example a bare number).
    static func parse(
        _ text: String,
        features: MathFeatureSet,
        locale: CalculationLocale
    ) -> ParsedExpression {
        let tokens: [MathToken]
        do {
            tokens = try MathLexer(featureSet: features, locale: locale).tokenize(text)
        } catch {
            return .notExpression
        }

        var parser = ExpressionParser(tokens: tokens, features: features)
        do {
            return .expression(try parser.parse(), tokens)
        } catch {
            return .notExpression
        }
    }

    nonisolated enum ParsedExpression {
        case notExpression
        case expression(MathExpression, [MathToken])
    }
}
