import AppKit
import Observation
import SwiftUI

/// Connects `ApplicationCatalog` and `CalculationEngine` to the pure
/// `LauncherSurface`: owns the query, resolves the selected row, and triggers
/// launches or copies.
struct LauncherView: View {
    let catalog: ApplicationCatalog
    let evaluators: LauncherQueryEvaluators
    let settings: LauncherSettings
    let session: LauncherSession
    let onDismiss: () -> Void
    let onHeightChange: (CGFloat) -> Void

    @State private var query = ""
    @State private var navigation = LauncherNavigationState()

    var body: some View {
        let presentation = presentation(for: query)
        let rows = presentation.list.rows
        let selectedIndex = LauncherSelection.resolvedIndex(
            in: rows,
            selectedID: navigation.selectedID
        )

        LauncherSurface(
            query: $query,
            content: presentation.content,
            list: presentation.list,
            selectedIndex: selectedIndex,
            isRefreshing: catalog.isRefreshing,
            copied: session.copied,
            loginSetting: LoginSettingValues.from(
                status: settings.launchAtLogin.status,
                isEnabled: settings.launchAtLogin.isEnabled
            ),
            onMove: { delta in
                navigation.move(in: rows, by: delta)
            },
            onSelect: { index in
                guard rows.indices.contains(index) else { return }
                navigation.selectedID = rows[index].id
            },
            onActivate: { row in
                activate(row)
            },
            onSubmit: {
                activate(
                    content: presentation.content,
                    selectedRow: LauncherSelection.selectedRow(
                        in: rows,
                        selectedID: navigation.selectedID
                    )
                )
            },
            onEscape: {
                switch LauncherEscape.effect(for: query) {
                case .clear:
                    query = ""
                case .dismiss:
                    onDismiss()
                }
            }
        )
        .onChange(of: query, initial: true) { _, _ in
            // New input always starts again at the first, automatically selected row.
            navigation.selectedID = nil
        }
        .onChange(of: presentation.list) { _, newList in
            // Rows changed shape (for example the setup row retired after
            // entering settings): do not carry a selection into the new list.
            navigation.selectedID = nil
            // The card rendered this frame; retire it so the next render no
            // longer shows it.
            if newList.elements.contains(.decoration(.card(LauncherListBuilder.infoCard))) {
                Task { await settings.consumeInfoCard() }
            }
        }
        .onChange(of: presentation.copyPayload, initial: true) { _, payload in
            session.setCopyPayload(payload)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            onHeightChange(height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func presentation(for query: String) -> LauncherPresentation {
        LauncherPresentation.resolve(
            LauncherQueryInput(
                query: query,
                applications: catalog.search(query),
                hasEnteredSettings: settings.hasEnteredSettings,
                showsCard: settings.cardPending,
                showsHomeApplications: !settings.homeApplications.isGranted
            ),
            using: evaluators
        )
    }

    private func activate(_ row: LauncherRow) {
        switch row.kind {
        case let .application(application):
            launch(application)

        case .setup:
            // Entering settings shows the settings list with its first-run
            // card; the card's render consumes the pending flag.
            query = "/"

        case .setting(.launchAtLogin):
            if settings.launchAtLogin.requiresApproval {
                settings.launchAtLogin.openSystemSettingsLoginItems()
            } else {
                Task { await settings.setEnabled(!settings.launchAtLogin.isEnabled) }
            }

        case .setting(.homeApplications):
            Task {
                if await settings.homeApplications.grant() {
                    await catalog.refresh(force: true)
                }
            }
        }
    }

    private func activate(content: LauncherContent, selectedRow: LauncherRow?) {
        switch content {
        case .applications:
            if let selectedRow {
                activate(selectedRow)
            }

        case let .calculation(value):
            session.copy(value.copyText)
            onDismiss()

        case let .conversion(value):
            session.copy(value.copyText)
            onDismiss()

        case .calculationFailure, .conversionFailure:
            break
        }
    }

    private func launch(_ application: InstalledApplication) {
        // Unstructured on purpose: the panel dismisses immediately and the
        // launch has to keep running after the view is gone.
        Task { try? await catalog.launch(application) }
        onDismiss()
    }
}

/// Owns the keyboard cursor. Keeping it in an observable reference type means
/// a burst of repeat-key events always reads the latest selection, even before
/// SwiftUI has rebuilt the view body between events.
@MainActor
@Observable
final class LauncherNavigationState {
    var selectedID: LauncherRowID?

    func move(in rows: [LauncherRow], by delta: Int) {
        guard let nextIndex = LauncherSelection.indexAfterMoving(
            in: rows,
            selectedID: selectedID,
            by: delta
        ) else {
            return
        }
        selectedID = rows[nextIndex].id
    }
}

/// Resolves which row is selected. An explicit selection survives result
/// updates while its row is still listed; otherwise the first row wins.
nonisolated enum LauncherSelection {
    static func resolvedIndex(
        in rows: [LauncherRow],
        selectedID: LauncherRowID?
    ) -> Int? {
        guard !rows.isEmpty else { return nil }
        guard let selectedID,
              let index = rows.firstIndex(where: { $0.id == selectedID })
        else {
            return 0
        }
        return index
    }

    /// The row Enter acts on: the explicitly selected one, or the first row
    /// when there is no selection yet.
    static func selectedRow(
        in rows: [LauncherRow],
        selectedID: LauncherRowID?
    ) -> LauncherRow? {
        guard let index = resolvedIndex(in: rows, selectedID: selectedID) else {
            return nil
        }
        return rows[index]
    }

    /// The row reached by moving from the current selection, clamped to the list.
    static func indexAfterMoving(
        in rows: [LauncherRow],
        selectedID: LauncherRowID?,
        by delta: Int
    ) -> Int? {
        guard let current = resolvedIndex(in: rows, selectedID: selectedID) else {
            return nil
        }
        return min(max(current + delta, 0), rows.count - 1)
    }
}
