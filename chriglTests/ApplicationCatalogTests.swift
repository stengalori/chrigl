import XCTest
@testable import chrigl

@MainActor
final class ApplicationCatalogTests: XCTestCase {
    @MainActor
    private final class FakeLauncher: ApplicationOpening {
        private(set) var opened: [InstalledApplication] = []
        var failure: Error?

        func open(_ application: InstalledApplication) async throws {
            if let failure {
                throw failure
            }
            opened.append(application)
        }
    }

    func testScanSearchLaunchAndHistory() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let applications = directory.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Safari",
            bundleIdentifier: "com.example.safari"
        )
        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Notes",
            bundleIdentifier: "com.example.notes"
        )

        let launcher = FakeLauncher()
        let catalog = ApplicationCatalog(
            scanner: ApplicationScanner(sources: [.directory(applications)]),
            cache: ApplicationCache(fileURL: directory.appendingPathComponent("cache.json")),
            historyStore: LaunchHistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            launcher: launcher
        )

        await catalog.prepareForPresentation()

        XCTAssertEqual(catalog.search("saf").map(\.displayName), ["Safari"])
        let safari = try XCTUnwrap(catalog.search("saf").first)

        try await catalog.launch(safari)
        XCTAssertEqual(launcher.opened, [safari])
        XCTAssertEqual(catalog.search("").first?.displayName, "Safari")
    }

    func testCuratedApplicationIsIndexedLaunchedAndRemembered() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let finderURL = try ApplicationTestSupport.makeApplication(
            in: directory,
            name: "Finder",
            bundleIdentifier: "com.apple.finder"
        )
        let launcher = FakeLauncher()
        let catalog = ApplicationCatalog(
            scanner: ApplicationScanner(sources: [
                    .bundle(finderURL, expectedBundleIdentifier: "com.apple.finder", aliases: [])
                ]),
            cache: ApplicationCache(fileURL: directory.appendingPathComponent("cache.json")),
            historyStore: LaunchHistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            launcher: launcher
        )

        await catalog.prepareForPresentation()

        XCTAssertEqual(catalog.search("finder").map(\.bundleIdentifier), ["com.apple.finder"])
        let finder = try XCTUnwrap(catalog.search("finder").first)

        try await catalog.launch(finder)
        XCTAssertEqual(launcher.opened, [finder])
        XCTAssertEqual(catalog.search("").first?.bundleIdentifier, "com.apple.finder")
    }

    func testEachPresentationRescansAndPicksUpNewApplications() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let applications = directory.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Safari",
            bundleIdentifier: "com.example.safari"
        )

        let catalog = ApplicationCatalog(
            scanner: ApplicationScanner(sources: [.directory(applications)]),
            cache: ApplicationCache(fileURL: directory.appendingPathComponent("cache.json")),
            historyStore: LaunchHistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            launcher: FakeLauncher()
        )

        await catalog.prepareForPresentation()
        XCTAssertEqual(catalog.search("saf").map(\.displayName), ["Safari"])

        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Notes",
            bundleIdentifier: "com.example.notes"
        )

        // A second presentation must rescan immediately, without waiting out a TTL.
        await catalog.prepareForPresentation()
        XCTAssertEqual(catalog.search("notes").map(\.displayName), ["Notes"])
    }

    func testPresentationDuringInFlightScanRescansAfterItCompletes() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let applications = directory.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Safari",
            bundleIdentifier: "com.example.safari"
        )

        let gate = CatalogScanGate()
        let catalog = ApplicationCatalog(
            scanner: ApplicationScanner(
                    sources: [.directory(applications)],
                    beforeScan: { await gate.wait() }
                ),
            cache: ApplicationCache(fileURL: directory.appendingPathComponent("cache.json")),
            historyStore: LaunchHistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            launcher: FakeLauncher()
        )

        let firstPresentation = Task { await catalog.prepareForPresentation() }
        await gate.waitForScanToStart()

        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Notes",
            bundleIdentifier: "com.example.notes"
        )

        // A presentation arriving while the first scan is still running must not
        // be coalesced away: it has to rescan once the in-flight scan finishes.
        await catalog.prepareForPresentation()

        gate.open()
        await firstPresentation.value

        XCTAssertEqual(catalog.search("notes").map(\.displayName), ["Notes"])
        XCTAssertEqual(catalog.search("safari").map(\.displayName), ["Safari"])
    }

    func testFailedLaunchForcesRescanAndKeepsCatalogFresh() async throws {
        let directory = try ApplicationTestSupport.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let applications = directory.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Safari",
            bundleIdentifier: "com.example.safari"
        )
        let notesURL = try ApplicationTestSupport.makeApplication(
            in: applications,
            name: "Notes",
            bundleIdentifier: "com.example.notes"
        )

        let launcher = FakeLauncher()
        launcher.failure = CocoaError(.fileNoSuchFile)
        let catalog = ApplicationCatalog(
            scanner: ApplicationScanner(sources: [.directory(applications)]),
            cache: ApplicationCache(fileURL: directory.appendingPathComponent("cache.json")),
            historyStore: LaunchHistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            launcher: launcher
        )

        await catalog.prepareForPresentation()
        let notes = try XCTUnwrap(catalog.search("notes").first)

        try FileManager.default.removeItem(at: notesURL)

        await XCTAssertThrowsErrorAsync {
            try await catalog.launch(notes)
        }

        // Let the forced rescan task launched by the failed open finish.
        await waitUntil { catalog.search("notes").isEmpty }
        XCTAssertTrue(catalog.search("notes").isEmpty)
    }

    private func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: @escaping @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

private final class CatalogScanGate: @unchecked Sendable {
    // One AsyncStream can only be iterated once, so track completion with a flag
    // instead of a second iterator on the same stream.
    private let lock = NSLock()
    private var isOpen = false
    private let opened = AsyncStream<Void>.makeStream()
    private let started = AsyncStream<Void>.makeStream()

    func wait() async {
        started.continuation.yield(())
        let alreadyOpen = lock.withLock { isOpen }
        if alreadyOpen { return }
        for await _ in opened.stream {
            return
        }
    }

    func waitForScanToStart() async {
        for await _ in started.stream {
            return
        }
    }

    func open() {
        lock.withLock { isOpen = true }
        opened.continuation.yield(())
    }
}

private func XCTAssertThrowsErrorAsync(
    _ expression: @escaping () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await expression()
        XCTFail("Expected an error to be thrown", file: file, line: line)
    } catch {
        // Expected.
    }
}
