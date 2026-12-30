import SwiftUI

/// Pure presentation of the launcher's content: a search field and either a
/// keyboard-navigable list of apps, settings, or the first-run prompt, a
/// calculation result, or a conversion, drawn on the panel's glass backing.
struct LauncherSurface: View {
    @Binding var query: String
    let content: LauncherContent
    let list: LauncherList
    let selectedIndex: Int?
    let isRefreshing: Bool
    let copied: Bool
    let loginSetting: LoginSettingValues
    let onMove: (Int) -> Void
    let onSelect: (Int) -> Void
    let onActivate: (LauncherRow) -> Void
    let onSubmit: () -> Void
    let onEscape: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFieldFocused: Bool

    private let maxVisibleRows = 7

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            contentArea
        }
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GlassBackingView(cornerRadius: LauncherStyle.cornerRadius)
        }
        .onExitCommand(perform: onEscape)
        .task {
            // Let the panel become key before the field claims first responder.
            await Task.yield()
            isFieldFocused = true
        }
    }

    private var rows: [LauncherRow] {
        list.rows
    }

    // MARK: - Search

    private var searchBar: some View {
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
            .focused($isFieldFocused)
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
                    isFieldFocused = true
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

    // MARK: - Content

    @ViewBuilder private var contentArea: some View {
        switch content {
        case .applications:
            listArea
        case let .calculation(value):
            calculationRow(value)
        case let .calculationFailure(failure):
            failureRow(failure)
        case let .conversion(value):
            conversionRow(value)
        case let .conversionFailure(failure):
            conversionFailureRow(failure)
        }
    }

    // MARK: - Results list

    @ViewBuilder private var listArea: some View {
        if rows.isEmpty && list.elements.isEmpty {
            if isRefreshing {
                statusMessage {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Searching applications…")
                    }
                }
            } else if !query.isEmpty {
                statusMessage {
                    Text("No results")
                }
            }
        } else if rows.isEmpty {
            // Settings namespace with no matching command.
            emptyListMessage
        } else {
            resultsList
        }
    }

    private var emptyListMessage: some View {
        statusMessage {
            Text("No results")
        }
    }

    private var resultsList: some View {
        let visibleRows = min(rows.count, maxVisibleRows)
        let listHeight = CGFloat(visibleRows) * LauncherMetrics.rowHeight
            + CGFloat(max(visibleRows - 1, 0)) * LauncherMetrics.rowSpacing
            + listDecorationHeight(within: visibleRows)

        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: LauncherMetrics.rowSpacing) {
                    ForEach(Array(list.elements.enumerated()), id: \.element.id) { _, element in
                        switch element {
                        case let .decoration(decoration):
                            decorationView(decoration)
                        case let .row(row):
                            rowButton(for: row, at: index(of: row))
                        }
                    }
                }
                .padding(.horizontal, LauncherMetrics.listInset)
            }
            .scrollIndicators(.automatic)
            .frame(height: listHeight)
            // Keeps the scroll indicator above the glass's rounded bottom corners.
            .padding(.bottom, LauncherMetrics.listBottomClearance)
            .onChange(of: selectedIndex) { _, _ in
                scrollToSelection(using: proxy)
            }
            .onChange(of: rows) { _, _ in
                scrollToSelection(using: proxy)
            }
        }
    }

    private func index(of row: LauncherRow) -> Int? {
        rows.firstIndex { $0.id == row.id }
    }

    @ViewBuilder private func decorationView(_ decoration: LauncherRowDecoration) -> some View {
        switch decoration {
        case let .sectionHeader(title):
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .frame(height: LauncherMetrics.headerHeight)
                .accessibilityAddTraits(.isHeader)
        case .divider:
            Divider()
                .padding(.horizontal, 12)
                .padding(.vertical, LauncherMetrics.dividerInset)
                .accessibilityHidden(true)
        case let .card(card):
            InfoCardView(card: card)
        }
    }

    private func listDecorationHeight(within visibleRows: Int) -> CGFloat {
        guard visibleRows > 0 else { return 0 }
        var height: CGFloat = 0
        var seen = 0
        for element in list.elements {
            switch element {
            case let .decoration(decoration):
                switch decoration {
                case .sectionHeader:
                    height += LauncherMetrics.headerHeight + LauncherMetrics.rowSpacing
                case .divider:
                    height += LauncherMetrics.dividerHeight + 2 * LauncherMetrics.dividerInset
                        + LauncherMetrics.rowSpacing
                case .card:
                    height += LauncherMetrics.cardHeight + LauncherMetrics.rowSpacing
                }
            case .row:
                seen += 1
                if seen == visibleRows { return height }
            }
        }
        return height
    }

    private func rowButton(for row: LauncherRow, at index: Int?) -> some View {
        let isSelected = index == selectedIndex

        return Button {
            onActivate(row)
        } label: {
            rowLabel(for: row, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onContinuousHover { phase in
            // Only pointer movement selects; scrolling under a resting pointer does not.
            guard case .active = phase, let index, index != selectedIndex else { return }
            onSelect(index)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func rowLabel(for row: LauncherRow, isSelected: Bool) -> some View {
        switch row.kind {
        case let .application(application):
            ApplicationRow(
                application: application,
                isSelected: isSelected,
                reduceMotion: reduceMotion
            )
        case let .setting(command):
            SettingsRow(
                title: command.title,
                caption: settingCaption(for: command),
                captionColor: loginSetting.requiresApproval ? .accentColor : .secondary,
                typeTag: row.type.tagTitle,
                isSelected: isSelected,
                reduceMotion: reduceMotion
            )
        case .setup:
            SettingsRow(
                title: LauncherListBuilder.setupTitle,
                caption: LauncherListBuilder.setupSubtitle,
                captionColor: .secondary,
                typeTag: row.type.tagTitle,
                isSelected: isSelected,
                reduceMotion: reduceMotion
            )
        }
    }

    private func settingCaption(for command: SettingsCommand) -> String {
        switch command {
        case .launchAtLogin:
            loginSetting.caption
        }
    }

    // MARK: - Result rows

    private func calculationRow(_ value: CalculationValue) -> some View {
        resultRow(displayText: value.displayText, swatch: nil)
    }

    private func conversionRow(_ value: ConversionValue) -> some View {
        resultRow(displayText: value.displayText, swatch: value.swatch)
    }

    private func resultRow(displayText: String, swatch: ColorSwatch?) -> some View {
        HStack(spacing: 12) {
            if let swatch {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(
                        red: swatch.red,
                        green: swatch.green,
                        blue: swatch.blue
                    ))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(.primary.opacity(0.15))
                    }
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }

            Text(displayText)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .truncationMode(.middle)

            Spacer(minLength: 12)

            Group {
                if copied {
                    Text("Copied")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("↵ Copy · ⌘C")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: LauncherMetrics.calculationRowHeight)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.18))
        }
        .padding(.horizontal, LauncherMetrics.listInset)
        .padding(.bottom, LauncherMetrics.listBottomClearance)
        .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: copied)
        .accessibilityElement(children: .combine)
    }

    private func failureRow(_ failure: CalculationFailure) -> some View {
        FailureRowView { FailureRowText.calculation(failure) }
    }

    private func conversionFailureRow(_ failure: ConversionFailure) -> some View {
        FailureRowView { FailureRowText.conversion(failure) }
    }

    private func statusMessage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: LauncherMetrics.rowHeight)
            .padding(.horizontal, 20)
            .padding(.bottom, LauncherMetrics.listBottomClearance)
            .accessibilityElement(children: .combine)
    }

    // MARK: - Scrolling

    private func listElementIndex(forRowAt rowIndex: Int) -> Int {
        var seen = 0
        for (index, element) in list.elements.enumerated() {
            if case .row = element {
                if seen == rowIndex { return index }
                seen += 1
            }
        }
        return list.elements.count - 1
    }

    private func scrollToSelection(using proxy: ScrollViewProxy) {
        guard let selectedIndex, rows.indices.contains(selectedIndex) else { return }
        let id = list.elements[listElementIndex(forRowAt: selectedIndex)].id
        if reduceMotion {
            proxy.scrollTo(id)
        } else {
            withAnimation(.snappy(duration: 0.15)) {
                proxy.scrollTo(id)
            }
        }
    }
}
