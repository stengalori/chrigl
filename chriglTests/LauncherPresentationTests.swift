import XCTest
@testable import chrigl

final class LauncherPresentationTests: XCTestCase {
    private let safari = ApplicationTestSupport.makeRecord("Safari")
    private let notes = ApplicationTestSupport.makeRecord("Notes")

    private func resolve(
        _ query: String,
        applications: [InstalledApplication],
        hasEnteredSettings: Bool = true,
        showsCard: Bool = false
    ) -> LauncherPresentation {
        LauncherPresentation.resolve(
            LauncherQueryInput(
                query: query,
                applications: applications,
                hasEnteredSettings: hasEnteredSettings,
                showsCard: showsCard
            ),
            using: LauncherQueryEvaluators()
        )
    }

    func testIdleListWithSetupRowLeadsTheApplications() {
        let presentation = resolve("", applications: [safari, notes], hasEnteredSettings: false)

        XCTAssertEqual(
            presentation.list.rows.map(\.kind),
            [.setup, .application(safari), .application(notes)]
        )
        XCTAssertTrue(presentation.list.elements.contains(.decoration(.sectionHeader("Settings"))))
        XCTAssertTrue(presentation.list.elements.contains(.decoration(.divider)))
    }

    func testIdleListAfterEnteringSettingsHasNoSetupRow() {
        let presentation = resolve("", applications: [safari], hasEnteredSettings: true)

        XCTAssertEqual(presentation.list.rows.map(\.kind), [.application(safari)])
        XCTAssertFalse(presentation.list.elements.contains { element in
            if case .row(let row) = element { return row.kind == .setup }
            return false
        })
    }

    func testTypingFiltersAndHidesTheSetupRow() {
        let presentation = resolve("saf", applications: [safari], hasEnteredSettings: false)

        XCTAssertEqual(presentation.list.rows.map(\.kind), [.application(safari)])
    }

    func testSlashPrefixNeverFallsThroughToApplications() {
        let presentation = resolve(
            "/",
            applications: [safari],
            hasEnteredSettings: false,
            showsCard: true
        )

        XCTAssertEqual(
            presentation.list.rows.map(\.kind),
            [.setting(.launchAtLogin), .setting(.homeApplications)]
        )
    }

    func testGrantedHomeApplicationsHidesTheSettingRow() {
        let presentation = LauncherPresentation.resolve(
            LauncherQueryInput(
                query: "/",
                applications: [safari],
                hasEnteredSettings: true,
                showsCard: false,
                showsHomeApplications: false
            ),
            using: LauncherQueryEvaluators()
        )

        XCTAssertEqual(presentation.list.rows.map(\.kind), [.setting(.launchAtLogin)])
    }

    func testFirstSettingsEntryShowsTheInfoCard() {
        let presentation = resolve(
            "/",
            applications: [],
            hasEnteredSettings: false,
            showsCard: true
        )

        XCTAssertEqual(
            presentation.list.elements.first,
            .decoration(.card(LauncherListBuilder.infoCard))
        )
    }

    func testLaterSettingsEntryHasNoInfoCard() {
        let presentation = resolve(
            "/",
            applications: [],
            hasEnteredSettings: true,
            showsCard: false
        )

        XCTAssertFalse(presentation.list.elements.contains { element in
            if case .decoration(.card) = element { return true }
            return false
        })
    }

    func testUnknownSlashCommandIsEmptyNotApplications() {
        let presentation = resolve("/zzz", applications: [safari], hasEnteredSettings: true)

        XCTAssertTrue(presentation.list.rows.isEmpty)
    }

    func testDivisionStillReachesTheCalculator() {
        let presentation = resolve("10/2", applications: [], hasEnteredSettings: true)

        guard case .calculation = presentation.content else {
            return XCTFail("10/2 should be a calculation, got \(presentation.content)")
        }
        XCTAssertEqual(presentation.copyPayload, "5")
    }
}

final class LauncherEscapeTests: XCTestCase {
    func testEmptyQueryDismisses() {
        XCTAssertEqual(LauncherEscape.effect(for: ""), .dismiss)
    }

    func testNonEmptyQueryClears() {
        XCTAssertEqual(LauncherEscape.effect(for: "saf"), .clear)
        XCTAssertEqual(LauncherEscape.effect(for: "/"), .clear)
    }
}
