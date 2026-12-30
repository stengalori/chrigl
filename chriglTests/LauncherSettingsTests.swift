import XCTest
@testable import chrigl

/// A scripted `LoginItemControlling` double. It lives in a reference type so
/// the test can observe calls and drive the status the system would report.
private final class FakeLoginItem: LoginItemControlling, @unchecked Sendable {
    enum Failure: Error { case registrationFailed }

    var status: LoginItemStatus = .notRegistered
    var registerError: Error?
    var unregisterError: Error?
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0
    private(set) var openSettingsCalls = 0

    func register() throws {
        registerCalls += 1
        if let registerError { throw registerError }
        status = .enabled
    }

    func unregister() throws {
        unregisterCalls += 1
        if let unregisterError { throw unregisterError }
        status = .notRegistered
    }

    func openSystemSettingsLoginItems() {
        openSettingsCalls += 1
    }
}

@MainActor
final class LauncherSettingsTests: XCTestCase {
    private struct TestSetup {
        let settings: LauncherSettings
        let store: SettingsStore
        let directory: URL
    }

    private func makeSettings(
        service: FakeLoginItem,
        stored: StoredSettings = StoredSettings(loginChoice: .undecided, hasEnteredSettings: false)
    ) async throws -> TestSetup {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        let store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        if stored != StoredSettings(loginChoice: .undecided, hasEnteredSettings: false) {
            try await store.save(stored)
        }
        let settings = LauncherSettings(store: store, service: service)
        return TestSetup(settings: settings, store: store, directory: directory)
    }

    func testFreshSettingsAreUndecidedAndNotEntered() async throws {
        let service = FakeLoginItem()
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        XCTAssertEqual(settings.launchAtLogin.choice, .undecided)
        XCTAssertFalse(settings.hasEnteredSettings)
        XCTAssertFalse(settings.launchAtLogin.isEnabled)
        XCTAssertEqual(caption(of: settings), "Enable launch at login")
        XCTAssertTrue(settings.cardPending)
    }

    private func caption(of settings: LauncherSettings) -> String {
        LoginSettingValues.from(
            status: settings.launchAtLogin.status,
            isEnabled: settings.launchAtLogin.isEnabled
        ).caption
    }

    func testEnablingRegistersAndPersists() async throws {
        let service = FakeLoginItem()
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let store = setup.store
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        await settings.setEnabled(true)

        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertEqual(settings.launchAtLogin.choice, .enabled)
        XCTAssertTrue(settings.launchAtLogin.isEnabled)
        XCTAssertEqual(caption(of: settings), "Disable launch at login")
        let saved = await store.load()
        XCTAssertEqual(saved.loginChoice, .enabled)
    }

    func testDisablingUnregistersAndPersists() async throws {
        let service = FakeLoginItem()
        service.status = .enabled
        let setup = try await makeSettings(
            service: service,
            stored: StoredSettings(loginChoice: .enabled, hasEnteredSettings: false)
        )
        let settings = setup.settings
        let store = setup.store
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        await settings.setEnabled(false)

        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertEqual(settings.launchAtLogin.choice, .disabled)
        XCTAssertFalse(settings.launchAtLogin.isEnabled)
        XCTAssertEqual(caption(of: settings), "Enable launch at login")
        let saved = await store.load()
        XCTAssertEqual(saved.loginChoice, .disabled)
    }

    func testRequiresApprovalTakesPrecedenceOverTheActionCaption() async throws {
        let service = FakeLoginItem()
        service.registerError = FakeLoginItem.Failure.registrationFailed
        service.status = .requiresApproval
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        await settings.setEnabled(true)

        XCTAssertTrue(settings.launchAtLogin.requiresApproval)
        XCTAssertFalse(settings.launchAtLogin.isEnabled)
        XCTAssertEqual(settings.launchAtLogin.choice, .enabled)
        XCTAssertEqual(caption(of: settings), "Enable launch at login in System Settings")
    }

    func testLiveStatusBeatsStoredChoice() async throws {
        let service = FakeLoginItem()
        service.status = .notRegistered
        let setup = try await makeSettings(
            service: service,
            stored: StoredSettings(loginChoice: .enabled, hasEnteredSettings: false)
        )
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()

        XCTAssertEqual(settings.launchAtLogin.choice, .enabled)
        XCTAssertFalse(settings.launchAtLogin.isEnabled)
        XCTAssertEqual(caption(of: settings), "Enable launch at login")
    }

    func testEnabledLoginItemReconcilesUndecidedChoice() async throws {
        let service = FakeLoginItem()
        service.status = .enabled
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let store = setup.store
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()

        XCTAssertTrue(settings.launchAtLogin.isEnabled)
        let saved = await store.load()
        XCTAssertEqual(saved.loginChoice, .enabled)
    }

    func testConsumeInfoCardRetiresItOnceAndPersists() async throws {
        let service = FakeLoginItem()
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let store = setup.store
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        XCTAssertTrue(settings.cardPending)

        await settings.consumeInfoCard()

        XCTAssertFalse(settings.cardPending)
        XCTAssertTrue(settings.hasEnteredSettings)
        let saved = await store.load()
        XCTAssertTrue(saved.hasEnteredSettings)
    }

    func testConsumedCardIsNotPendingAfterReload() async throws {
        let service = FakeLoginItem()
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))

        let first = LauncherSettings(store: store, service: service)
        await first.load()
        await first.consumeInfoCard()

        let second = LauncherSettings(store: store, service: service)
        await second.load()
        XCTAssertFalse(second.cardPending)
        XCTAssertTrue(second.hasEnteredSettings)
    }

    func testEnteredSettingsIsLoadedFromStore() async throws {
        let service = FakeLoginItem()
        let setup = try await makeSettings(
            service: service,
            stored: StoredSettings(loginChoice: .disabled, hasEnteredSettings: true)
        )
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()

        XCTAssertTrue(settings.hasEnteredSettings)
        XCTAssertFalse(settings.cardPending)
        XCTAssertEqual(settings.launchAtLogin.choice, .disabled)
    }

    func testRegistrationFailureIsObservable() async throws {
        let service = FakeLoginItem()
        service.registerError = FakeLoginItem.Failure.registrationFailed
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        await settings.setEnabled(true)

        XCTAssertNotNil(settings.launchAtLogin.lastError)
    }

    func testSuccessfulRegistrationClearsPreviousError() async throws {
        let service = FakeLoginItem()
        service.registerError = FakeLoginItem.Failure.registrationFailed
        let setup = try await makeSettings(service: service)
        let settings = setup.settings
        let directory = setup.directory
        defer { try? FileManager.default.removeItem(at: directory) }

        await settings.load()
        await settings.setEnabled(true)
        XCTAssertNotNil(settings.launchAtLogin.lastError)

        service.registerError = nil
        await settings.setEnabled(true)

        XCTAssertNil(settings.launchAtLogin.lastError)
    }
}
