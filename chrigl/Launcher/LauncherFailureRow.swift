import SwiftUI

/// The single-line row shown when a calculation or conversion cannot produce a
/// result. User-facing error text lives here, never in the pure engines.
struct FailureRowView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .frame(height: LauncherMetrics.calculationRowHeight)
            .padding(.horizontal, LauncherMetrics.listInset)
            .padding(.bottom, LauncherMetrics.listBottomClearance)
            .accessibilityElement(children: .combine)
    }
}

enum FailureRowText {
    @ViewBuilder
    static func calculation(_ failure: CalculationFailure) -> some View {
        switch failure {
        case .divisionByZero:
            Text("Division by zero")
        case .moduloByZero:
            Text("Modulo by zero")
        case .domain:
            Text("Undefined result")
        case .overflow:
            Text("Result is too large")
        case .invalidFactorial:
            Text("Factorial needs a non-negative whole number")
        case .invalidArgument:
            Text("Invalid function argument")
        }
    }

    @ViewBuilder
    static func conversion(_ failure: ConversionFailure) -> some View {
        switch failure {
        case .belowAbsoluteZero:
            Text("Temperature is below absolute zero")
        case .incompatibleUnits:
            Text("Incompatible units")
        case .unknownTargetUnit:
            Text("Unknown target unit")
        case .invalidColor:
            Text("Invalid color")
        case let .calculation(calculationFailure):
            calculation(calculationFailure)
        }
    }
}
