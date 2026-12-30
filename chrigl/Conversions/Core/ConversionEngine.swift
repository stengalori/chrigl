import Foundation

/// The single entry point for unit and colour conversions.
nonisolated struct ConversionEngine: Sendable {
    static let maximumInputLength = 512

    let set: ConversionSet
    let locale: CalculationLocale
    let features: MathFeatureSet
    private let formatter: CalculationNumberFormatter

    init(
        set: ConversionSet = .standard,
        locale: CalculationLocale = .current,
        features: MathFeatureSet = .standard
    ) {
        self.set = set
        self.locale = locale
        self.features = features
        self.formatter = CalculationNumberFormatter(locale: locale)
    }

    func evaluate(_ input: String) -> ConversionOutcome {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maximumInputLength else {
            return .notConversion
        }

        for rule in set.rules {
            switch rule.evaluate(trimmed) {
            case .notRecognized:
                continue
            case let .result(value):
                return .result(value)
            case let .failure(failure):
                return .failure(failure)
            }
        }

        let parts = splitTarget(trimmed)
        let quantity = parseQuantity(parts.source)
            ?? parseImplicitBaseQuantity(sourceText: parts.source, targetText: parts.target)
        guard let quantity else { return .notConversion }
        switch quantity {
        case let .failure(failure):
            return .failure(failure)
        case let .success(magnitude, sourceBinding):
            return convert(magnitude: magnitude, source: sourceBinding, targetText: parts.target)
        }
    }

    // MARK: - Parsing

    private enum QuantityParseResult {
        case success(Double, ConversionSet.UnitBinding)
        case failure(ConversionFailure)
    }

    /// Splits a top-level standalone `in` keyword into source and target text.
    /// Parenthesised occurrences and trailing incomplete `in` are ignored.
    private func splitTarget(_ text: String) -> (source: String, target: String?) {
        let characters = Array(text)
        var depth = 0
        var splitIndex: Int?

        for index in characters.indices {
            switch characters[index] {
            case "(":
                depth += 1
            case ")":
                depth = max(0, depth - 1)
            default:
                break
            }

            guard depth == 0,
                  index + 1 < characters.count,
                  characters[index] == "i" || characters[index] == "I",
                  characters[index + 1] == "n" || characters[index + 1] == "N",
                  index > 0,
                  characters[index - 1].isWhitespace,
                  index + 2 < characters.count,
                  characters[index + 2].isWhitespace
            else {
                continue
            }
            splitIndex = index
        }

        guard let splitIndex else { return (text, nil) }
        let source = String(characters[..<splitIndex])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let target = String(characters[(splitIndex + 2)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !target.isEmpty else { return (text, nil) }
        return (source, target)
    }

    /// Handles expressions such as `acos(0) in deg`, where the target's domain
    /// declares an implicit source unit (radians for angles).
    private func parseImplicitBaseQuantity(
        sourceText: String,
        targetText: String?
    ) -> QuantityParseResult? {
        guard let targetText,
              let target = set.binding(for: targetText)
        else {
            return nil
        }
        let domain = set.domain(for: target)
        guard let implicitID = domain.implicitSourceUnitID,
              let unitIndex = domain.units.firstIndex(where: { $0.id == implicitID })
        else {
            return nil
        }

        switch evaluateMagnitude(sourceText) {
        case .syntaxFailure:
            return nil
        case let .calculationFailure(failure):
            return .failure(.calculation(failure))
        case let .value(value):
            return .success(
                value,
                ConversionSet.UnitBinding(domainIndex: target.domainIndex, unitIndex: unitIndex)
            )
        }
    }

    private func parseQuantity(_ text: String) -> QuantityParseResult? {
        // Aliases are case-insensitive, and math identifiers are lowercased by the lexer.
        let characters = Array(text.lowercased())

        for entry in set.aliasesLongestFirst {
            let alias = Array(entry.alias)
            guard characters.count > alias.count,
                  characters.suffix(alias.count).elementsEqual(alias)
            else {
                continue
            }

            let magnitudeText = String(characters.dropLast(alias.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !magnitudeText.isEmpty else { continue }

            switch evaluateMagnitude(magnitudeText) {
            case .syntaxFailure:
                continue
            case let .calculationFailure(failure):
                return .failure(.calculation(failure))
            case let .value(value):
                return .success(value, entry.binding)
            }
        }
        return nil
    }

    private enum MagnitudeOutcome {
        case syntaxFailure
        case calculationFailure(CalculationFailure)
        case value(Double)
    }

    private func evaluateMagnitude(_ text: String) -> MagnitudeOutcome {
        switch MathPipeline.evaluate(text, features: features, locale: locale) {
        case .notExpression:
            return .syntaxFailure
        case let .value(value):
            return .value(value)
        case let .failure(failure):
            return .calculationFailure(failure)
        }
    }

    // MARK: - Converting

    private func convert(
        magnitude: Double,
        source: ConversionSet.UnitBinding,
        targetText: String?
    ) -> ConversionOutcome {
        let domain = set.domain(for: source)
        let sourceUnit = set.unit(for: source)
        let baseValue = sourceUnit.toBase(magnitude)

        let targetUnit: ConversionUnit
        if let targetText {
            guard let target = set.binding(for: targetText) else {
                return .failure(.unknownTargetUnit)
            }
            guard target.domainIndex == source.domainIndex else {
                return .failure(.incompatibleUnits)
            }
            targetUnit = set.unit(for: target)
        } else {
            targetUnit = domain.preferredTarget(sourceUnit, baseValue, domain.units)
                ?? sourceUnit
        }

        if let failure = domain.validateBase(baseValue) {
            return .failure(failure)
        }

        let converted = targetUnit.fromBase(baseValue)
        guard converted.isFinite else {
            return .failure(.calculation(.overflow))
        }
        return .result(format(converted, in: targetUnit))
    }

    private func format(_ value: Double, in unit: ConversionUnit) -> ConversionValue {
        let number = formatter.format(value)
        switch unit.label {
        case let .fixed(symbol, attached):
            let separator = attached ? "" : " "
            return ConversionValue(
                displayText: "\(number.displayText)\(separator)\(symbol)",
                copyText: "\(number.copyText)\(separator)\(symbol)"
            )
        case let .counted(singular, plural):
            let name = abs(value) == 1 ? singular : plural
            return ConversionValue(
                displayText: "\(number.displayText) \(name)",
                copyText: "\(number.copyText) \(name)"
            )
        }
    }
}
