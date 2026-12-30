import XCTest
@testable import chrigl

final class SettingsQueryTests: XCTestCase {
    func testBareSlashShowsAllSettings() {
        XCTAssertEqual(SettingsQuery.parse("/"), .all)
    }

    func testSlashWithTermFilters() {
        XCTAssertEqual(SettingsQuery.parse("/launch"), .filter("launch"))
        XCTAssertEqual(SettingsQuery.parse(" /launch "), .notSettings)
        XCTAssertEqual(SettingsQuery.parse("/ launch "), .filter("launch"))
    }

    func testNonLeadingSlashIsNotSettings() {
        XCTAssertEqual(SettingsQuery.parse("10/2"), .notSettings)
        XCTAssertEqual(SettingsQuery.parse(""), .notSettings)
        XCTAssertEqual(SettingsQuery.parse("launch"), .notSettings)
    }

    func testFilterMatchesTitleAndKeywords() {
        XCTAssertEqual(SettingsSearch.search(.filter("launch")), [.launchAtLogin])
        XCTAssertEqual(SettingsSearch.search(.filter("login")), [.launchAtLogin])
        XCTAssertEqual(SettingsSearch.search(.filter("start")), [.launchAtLogin])
        XCTAssertEqual(SettingsSearch.search(.filter("LAUNCH")), [.launchAtLogin])
    }

    func testUnknownFilterReturnsNoCommands() {
        XCTAssertEqual(SettingsSearch.search(.filter("zzz")), [])
    }

    func testAllQueryReturnsEveryCommand() {
        XCTAssertEqual(SettingsSearch.search(.all), SettingsCommand.allCases)
    }

    func testHomeApplicationsCommandMatchesTitleAndKeywords() {
        XCTAssertEqual(SettingsSearch.search(.filter("home")), [.homeApplications])
        XCTAssertEqual(SettingsSearch.search(.filter("applications")), [.homeApplications])
        XCTAssertEqual(SettingsSearch.search(.filter("folder")), [.homeApplications])
    }

    func testHomeApplicationsIsHiddenOnceAccessIsGranted() {
        XCTAssertEqual(SettingsSearch.search(.all, showsHomeApplications: false), [.launchAtLogin])
        XCTAssertEqual(SettingsSearch.search(.filter("home"), showsHomeApplications: false), [])
    }
}
