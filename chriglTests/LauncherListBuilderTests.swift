import XCTest
@testable import chrigl

final class LauncherListBuilderTests: XCTestCase {
    private let safari = ApplicationTestSupport.makeRecord("Safari")
    private let notes = ApplicationTestSupport.makeRecord("Notes")

    func testSingleTypeListHasNoHeaderOrDivider() {
        let list = LauncherListBuilder.sections(
            [.application(safari), .application(notes)]
        )

        XCTAssertEqual(
            list.elements,
            [.row(.application(safari)), .row(.application(notes))]
        )
    }

    func testMixedListGroupsSettingsBeforeAppsWithHeaderAndDividerBetween() {
        let list = LauncherListBuilder.sections([
            .application(safari),
            .setting(.launchAtLogin),
            .application(notes)
        ])

        XCTAssertEqual(list.elements, [
            .decoration(.sectionHeader("Settings")),
            .row(.setting(.launchAtLogin)),
            .decoration(.divider),
            .decoration(.sectionHeader("App")),
            .row(.application(safari)),
            .row(.application(notes))
        ])
    }

    func testDecorationsAreNotSelectableRows() {
        let list = LauncherListBuilder.sections([
            .setup(),
            .application(safari)
        ])

        XCTAssertEqual(list.rows.map(\.kind), [.setup, .application(safari)])
        XCTAssertTrue(list.elements.contains(.decoration(.sectionHeader("Settings"))))
        XCTAssertTrue(list.elements.contains(.decoration(.sectionHeader("App"))))
        XCTAssertTrue(list.elements.contains(.decoration(.divider)))
    }

    func testSetupRowComesBeforeApps() {
        let list = LauncherListBuilder.idle(query: "", applications: [safari], hasEnteredSettings: false)

        XCTAssertEqual(
            list.rows.map(\.kind),
            [.setup, .application(safari)]
        )
    }

    func testNoSetupRowAfterEnteringSettingsOrWhileTyping() {
        let entered = LauncherListBuilder.idle(query: "", applications: [safari], hasEnteredSettings: true)
        let typed = LauncherListBuilder.idle(query: "saf", applications: [safari], hasEnteredSettings: false)

        XCTAssertEqual(entered.rows.map(\.kind), [.application(safari)])
        XCTAssertEqual(typed.rows.map(\.kind), [.application(safari)])
    }

    func testCardLeadsTheSettingsSectionWhenPresent() {
        let list = LauncherListBuilder.settings(matching: SettingsCommand.allCases, showsCard: true)

        XCTAssertEqual(list.elements, [
            .decoration(.card(LauncherListBuilder.infoCard)),
            .row(.setting(.launchAtLogin)),
            .row(.setting(.homeApplications))
        ])
    }

    func testCardIsAbsentAfterFirstEntry() {
        let list = LauncherListBuilder.settings(matching: SettingsCommand.allCases, showsCard: false)

        XCTAssertEqual(list.elements, [
            .row(.setting(.launchAtLogin)),
            .row(.setting(.homeApplications))
        ])
    }

    func testSettingsListContainsNoSetupOrApplicationRows() {
        let list = LauncherListBuilder.settings(matching: SettingsCommand.allCases, showsCard: true)

        XCTAssertTrue(list.rows.allSatisfy { row in
            if case .setting = row.kind { return row.type == .settings }
            return false
        })
    }
}
