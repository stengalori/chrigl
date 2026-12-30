import XCTest
@testable import chrigl

@MainActor
final class HomeApplicationsSettingTests: XCTestCase {
    private final class FakeAccess: HomeApplicationsAccessing {
        var isGranted = false
        var grantedURL: URL?
        private(set) var grantCalls = 0

        func grant() async -> Bool {
            grantCalls += 1
            isGranted = true
            grantedURL = URL(fileURLWithPath: "/Users/example/Applications", isDirectory: true)
            return true
        }

        func resolveURL() -> URL? {
            isGranted ? grantedURL : nil
        }
    }

    func testStartsNotGranted() async {
        let setting = HomeApplicationsSetting(access: FakeAccess())
        await setting.load()
        XCTAssertFalse(setting.isGranted)
    }

    func testGrantMakesItGrantedAndKeepsTheURL() async {
        let access = FakeAccess()
        let setting = HomeApplicationsSetting(access: access)

        let granted = await setting.grant()

        XCTAssertTrue(granted)
        XCTAssertEqual(access.grantCalls, 1)
        XCTAssertTrue(setting.isGranted)
        XCTAssertNotNil(setting.resolveURL())
    }

    func testGrantIsNotRequestedBeforeTheUserAsks() async {
        let access = FakeAccess()
        let setting = HomeApplicationsSetting(access: access)
        await setting.load()
        XCTAssertEqual(access.grantCalls, 0)
    }
}
