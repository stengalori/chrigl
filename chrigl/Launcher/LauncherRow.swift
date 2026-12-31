import Foundation

/// Identity of a row the launcher can show. The ID determines what Enter does,
/// so activation never depends on a row's position in any one list.
nonisolated enum LauncherRowID: Hashable, Sendable {
    case application(InstalledApplication.ID)
    case setting(SettingsCommand.ID)
    case setup
}

/// The kind of a row, used for grouping and for the trailing type tag.
nonisolated enum RowType: Sendable {
    case settings
    case app

    /// The order in which sections appear in a mixed list.
    static let sectionOrder: [RowType] = [.settings, .app]

    /// The name of the type, used for section headers.
    var title: String {
        switch self {
        case .settings: "Settings"
        case .app: "App"
        }
    }

    /// The tag shown at the end of the row. Apps are the default content and
    /// carry no tag.
    var tagTitle: String? {
        switch self {
        case .settings: "Settings"
        case .app: nil
        }
    }
}

/// A non-selectable info card shown at the top of the settings list.
nonisolated struct InfoCard: Hashable, Sendable {
    let title: String
    let message: String
}

/// One selectable row of the launcher list.
nonisolated struct LauncherRow: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case application(InstalledApplication)
        case setting(SettingsCommand)
        /// The one-shot "Setup chrigl" row in the idle list.
        case setup
    }

    let id: LauncherRowID
    let type: RowType
    let kind: Kind

    static func application(_ application: InstalledApplication) -> LauncherRow {
        LauncherRow(
            id: .application(application.id),
            type: .app,
            kind: .application(application)
        )
    }

    static func setting(_ command: SettingsCommand) -> LauncherRow {
        LauncherRow(
            id: .setting(command.id),
            type: .settings,
            kind: .setting(command)
        )
    }

    static func setup() -> LauncherRow {
        LauncherRow(id: .setup, type: .settings, kind: .setup)
    }
}

/// A non-selectable element in the launcher list.
nonisolated enum LauncherRowDecoration: Hashable, Sendable {
    case sectionHeader(String)
    case divider
    case card(InfoCard)
}

/// One element of the vertical list: a selectable row, or a decoration.
nonisolated enum LauncherListElement: Identifiable, Equatable, Sendable {
    case row(LauncherRow)
    case decoration(LauncherRowDecoration)

    var id: String {
        switch self {
        case let .row(row):
            switch row.id {
            case let .application(id):
                return "application:\(id.absoluteString)"
            case let .setting(id):
                return "setting:\(id.rawValue)"
            case .setup:
                return "setup"
            }
        case let .decoration(decoration):
            switch decoration {
            case let .sectionHeader(title):
                return "header:\(title)"
            case .divider:
                return "divider"
            case let .card(card):
                return "card:\(card.title)"
            }
        }
    }
}

/// A full list presentation: elements in order plus the selectable rows among
/// them. Building this is pure so the rules can be unit-tested without SwiftUI.
nonisolated struct LauncherList: Equatable, Sendable {
    let elements: [LauncherListElement]

    var rows: [LauncherRow] {
        elements.compactMap { element in
            guard case let .row(row) = element else { return nil }
            return row
        }
    }

    init(_ elements: [LauncherListElement] = []) {
        self.elements = elements
    }
}

/// Derives the list's sections, headers, and dividers from its rows. Ordering
/// and decoration placement are computed once here rather than hand-sequenced
/// by callers.
nonisolated enum LauncherListBuilder {
    static let setupTitle = "Setup chrigl"
    static let setupSubtitle = "Open settings"
    static let infoCard = InfoCard(
        title: "Settings live behind /",
        message: "Type / and press Enter to change a setting."
    )

    /// Sectioned layout for a set of rows. Sections are grouped by row type;
    /// a header is rendered only when more than one type is present, and the
    /// divider sits between sections rather than under a header.
    static func sections(
        _ rows: [LauncherRow],
        leading card: InfoCard? = nil
    ) -> LauncherList {
        let presentTypes = Set(rows.map(\.type))
        let showsHeader = presentTypes.count > 1

        var elements: [LauncherListElement] = []
        for type in RowType.sectionOrder where presentTypes.contains(type) {
            if !elements.isEmpty {
                elements.append(.decoration(.divider))
            }
            if showsHeader {
                elements.append(.decoration(.sectionHeader(type.title)))
            }
            if type == .settings, let card {
                elements.append(.decoration(.card(card)))
            }
            for row in rows where row.type == type {
                elements.append(.row(row))
            }
        }
        return LauncherList(elements)
    }

    /// Settings namespace: the matching setting rows, plus the info card on
    /// first entry. There is never a fall-through to applications.
    static func settings(matching commands: [SettingsCommand], showsCard: Bool) -> LauncherList {
        let rows = commands.map { LauncherRow.setting($0) }
        return sections(rows, leading: showsCard ? infoCard : nil)
    }

    /// The idle list: the one-shot setup row leads the applications while the
    /// user has never entered the settings namespace.
    static func idle(
        query: String,
        applications: [InstalledApplication],
        hasEnteredSettings: Bool
    ) -> LauncherList {
        var rows: [LauncherRow] = []
        if query.isEmpty, !hasEnteredSettings {
            rows.append(.setup())
        }
        rows.append(contentsOf: applications.map { .application($0) })
        return sections(rows)
    }
}
