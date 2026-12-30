import SwiftUI

/// The launcher's single input field: search prompt, keyboard navigation, and
/// the clear button.
struct LauncherSearchBar: View {
    @Binding var query: String
    let isFieldFocused: FocusState<Bool>.Binding
    let onMove: (Int) -> Void
    let onSubmit: () -> Void
    let onEscape: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(
                "Search apps or calculate",
                text: $query,
                prompt: Text("Search apps or calculate")
            )
            .textFieldStyle(.plain)
            .font(.system(size: 22))
            .focused(isFieldFocused)
            .autocorrectionDisabled()
            .onSubmit(onSubmit)
            // Include `.repeat` so holding an arrow key keeps moving the selection.
            .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in
                onMove(-1)
                return .handled
            }
            .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in
                onMove(1)
                return .handled
            }
            .onKeyPress(.escape) {
                onEscape()
                return .handled
            }

            if !query.isEmpty {
                Button {
                    query = ""
                    isFieldFocused.wrappedValue = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.tertiary)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
