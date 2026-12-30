import Darwin
import XCTest
@testable import chrigl

final class ApplicationScannerTests: XCTestCase {
    func testScanFindsValidApplicationsInNestedFolders() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let safari = try ApplicationTestSupport.makeApplication(
            in: root,
            name: "Safari",
            bundleIdentifier: "com.example.safari"
        )
        let utilities = root.appendingPathComponent("Utilities", isDirectory: true)
        try FileManager.default.createDirectory(at: utilities, withIntermediateDirectories: true)
        let terminal = try ApplicationTestSupport.makeApplication(
            in: utilities,
            name: "Terminal",
            bundleIdentifier: "com.example.terminal"
        )

        let result = try await ApplicationScanner(sources: [.directory(root)]).scan()

        let rootResult = try XCTUnwrap(result.first)
        XCTAssertNil(rootResult.failureDescription)
        XCTAssertEqual(
            rootResult.applications?.map(\.bundleURL).sorted { $0.path < $1.path },
            [safari, terminal].sorted { $0.path < $1.path }
        )
        XCTAssertEqual(rootResult.applications?.first?.bundleIdentifier, "com.example.safari")
    }

    func testScanSkipsHelpersInvalidBundlesAndSymlinks() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let outer = try ApplicationTestSupport.makeApplication(in: root, name: "Outer")
        let frameworks = outer.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        try ApplicationTestSupport.makeApplication(in: frameworks, name: "Helper")

        try ApplicationTestSupport.makeApplication(
            in: root,
            name: "Missing Executable",
            createExecutable: false
        )
        try ApplicationTestSupport.makeApplication(
            in: root,
            name: "Not Executable",
            executablePermissions: 0o644
        )
        try ApplicationTestSupport.makeApplication(
            in: root,
            name: "Malformed",
            createInfoPlist: false
        )

        let bareFile = root.appendingPathComponent("NotAnApp.app", isDirectory: false)
        try Data("not a bundle".utf8).write(to: bareFile)

        let valid = try ApplicationTestSupport.makeApplication(in: root, name: "Linked Target")
        let link = root.appendingPathComponent("Linked.app", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: valid)

        let hidden = root.appendingPathComponent(".hidden", isDirectory: true)
        try ApplicationTestSupport.makeApplication(in: hidden, name: "Hidden")

        let result = try await ApplicationScanner(sources: [.directory(root)]).scan()
        let applications = try XCTUnwrap(result.first?.applications)

        XCTAssertEqual(Set(applications.map(\.displayName)), ["Outer", "Linked Target"])
    }

    func testScanRejectsExecutableOutsideTheBundle() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let outside = root.appendingPathComponent("Outside", isDirectory: false)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: outside)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outside.path)

        try ApplicationTestSupport.makeApplication(
            in: root,
            name: "Escaping",
            executableName: "../../../Outside"
        )

        let result = try await ApplicationScanner(sources: [.directory(root)]).scan()
        XCTAssertTrue(try XCTUnwrap(result.first?.applications).isEmpty)
    }

    func testMissingRootIsAnEmptySuccessfulScan() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let missingRoot = root.appendingPathComponent("Missing", isDirectory: true)
        let result = try await ApplicationScanner(sources: [.directory(missingRoot)]).scan()

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.applications, [])
        XCTAssertNil(result.first?.failureDescription)
    }

    func testRootThatIsAFileReportsFailure() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileRoot = root.appendingPathComponent("Not A Folder", isDirectory: false)
        try Data("file".utf8).write(to: fileRoot)

        let result = try await ApplicationScanner(sources: [.directory(fileRoot)]).scan()

        XCTAssertNil(result.first?.applications)
        XCTAssertNotNil(result.first?.failureDescription)
    }

    func testDuplicateRootsAreCollapsed() async throws {
        let root = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let scanner = ApplicationScanner(sources: [.directory(root), .directory(root)])
        let result = try await scanner.scan()

        XCTAssertEqual(result.count, 1)
    }

    func testDefaultDirectorySourcesCoverSystemAndLocalApplications() throws {
        let locations = ApplicationScanner.defaultDirectorySources.map(\.location.path)
        XCTAssertTrue(locations.contains("/Applications"))
        XCTAssertTrue(locations.contains("/System/Applications"))
    }

    func testDefaultDirectorySourcesExcludeTheUserApplicationsFolder() throws {
        // The user's ~/Applications is only readable after a sandbox grant, so
        // the default scan must not include it.
        let locations = ApplicationScanner.defaultDirectorySources.map(\.location.path)

        let passwordEntry = try XCTUnwrap(getpwuid(getuid()))
        let homePath = String(cString: try XCTUnwrap(passwordEntry.pointee.pw_dir))
        let userApplications = URL(fileURLWithPath: homePath, isDirectory: true)
            .appendingPathComponent("Applications", isDirectory: true)
            .path

        XCTAssertFalse(locations.contains(userApplications))
        XCTAssertFalse(locations.contains { $0.contains("/Library/Containers/") })
    }

    func testUserHomeDirectoryResolvesTheRealHome() throws {
        let home = try XCTUnwrap(ApplicationScanner.userHomeDirectory())
        let passwordEntry = try XCTUnwrap(getpwuid(getuid()))
        let homePath = String(cString: try XCTUnwrap(passwordEntry.pointee.pw_dir))
        XCTAssertEqual(home.path, URL(fileURLWithPath: homePath, isDirectory: true).path)
    }

    func testBundleSourceValidatesOneApplicationAndAppliesAliases() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let settings = try ApplicationTestSupport.makeApplication(
            in: directory,
            name: "System Settings",
            bundleIdentifier: "com.apple.systempreferences"
        )
        try ApplicationTestSupport.makeApplication(
            in: directory,
            name: "Unrelated",
            bundleIdentifier: "com.example.unrelated"
        )

        let source = ApplicationSource.bundle(
            settings,
            expectedBundleIdentifier: "com.apple.systempreferences",
            aliases: ["Settings"]
        )
        let results = try await ApplicationScanner(sources: [source]).scan()
        let applications = try XCTUnwrap(results.first?.applications)

        XCTAssertEqual(applications.count, 1)
        XCTAssertEqual(applications.first?.displayName, "System Settings")
        XCTAssertTrue(applications.first?.searchableNames.contains("Settings") == true)
        XCTAssertNil(results.first?.failureDescription)
    }

    func testBundleSourceRejectsMismatchedBundleIdentifier() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let application = try ApplicationTestSupport.makeApplication(
            in: directory,
            name: "Not Finder",
            bundleIdentifier: "com.example.not-finder"
        )

        let source = ApplicationSource.bundle(
            application,
            expectedBundleIdentifier: "com.apple.finder",
            aliases: []
        )
        let results = try await ApplicationScanner(sources: [source]).scan()

        XCTAssertEqual(results.first?.applications, [])
        XCTAssertNil(results.first?.failureDescription)
    }

    func testMissingBundleSourceIsSkipped() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let missing = directory.appendingPathComponent("Missing.app", isDirectory: true)
        let source = ApplicationSource.bundle(
            missing,
            expectedBundleIdentifier: "com.apple.finder",
            aliases: []
        )
        let results = try await ApplicationScanner(sources: [source]).scan()

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.applications, [])
        XCTAssertNil(results.first?.failureDescription)
    }
}
