import XCTest
@testable import chrigl

final class ApplicationSearchTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testExactNameBeatsPrefix() {
        let snapshot = ApplicationSnapshot(applications: [
            ApplicationTestSupport.makeRecord("Safari Technology Preview"),
            ApplicationTestSupport.makeRecord("Safari"),
            ApplicationTestSupport.makeRecord("Google Chrome")
        ])

        let results = snapshot.search("safari", now: now)

        XCTAssertEqual(results.first?.displayName, "Safari")
        XCTAssertEqual(results.map(\.displayName), ["Safari", "Safari Technology Preview"])
    }

    func testPrefixMatch() {
        let snapshot = ApplicationSnapshot(applications: [
            ApplicationTestSupport.makeRecord("Safari"),
            ApplicationTestSupport.makeRecord("Google Chrome")
        ])

        XCTAssertEqual(snapshot.search("chr", now: now).first?.displayName, "Google Chrome")
        XCTAssertEqual(snapshot.search("saf", now: now).first?.displayName, "Safari")
    }

    func testInitialsMatchApplicationsWithSeveralWords() {
        let visualStudioCode = ApplicationTestSupport.makeRecord(
            "Visual Studio Code",
            aliases: ["Visual Studio Code", "Code"]
        )
        let snapshot = ApplicationSnapshot(applications: [visualStudioCode])

        XCTAssertEqual(snapshot.search("vsc", now: now).map(\.displayName), ["Visual Studio Code"])
        XCTAssertEqual(snapshot.search("vs code", now: now).map(\.displayName), ["Visual Studio Code"])
        XCTAssertEqual(snapshot.search("vscode", now: now).map(\.displayName), ["Visual Studio Code"])
    }

    func testSearchFindsAliases() {
        let visualStudioCode = ApplicationTestSupport.makeRecord(
            "Visual Studio Code",
            aliases: ["Visual Studio Code", "Code"]
        )
        let snapshot = ApplicationSnapshot(applications: [visualStudioCode])

        XCTAssertEqual(snapshot.search("code", now: now).first?.displayName, "Visual Studio Code")
    }

    func testCaseAndDiacriticFolding() {
        let editor = ApplicationTestSupport.makeRecord("Éditeur")
        let snapshot = ApplicationSnapshot(applications: [editor])

        XCTAssertEqual(snapshot.search("editeur", now: now).first?.displayName, "Éditeur")
        XCTAssertEqual(snapshot.search("ÉDITEUR", now: now).first?.displayName, "Éditeur")
    }

    func testFuzzySubsequenceMatch() {
        let safari = ApplicationTestSupport.makeRecord("Safari")
        let snapshot = ApplicationSnapshot(applications: [safari])

        XCTAssertEqual(snapshot.search("sfr", now: now).first?.displayName, "Safari")
        XCTAssertEqual(snapshot.search("sari", now: now).first?.displayName, "Safari")
    }

    func testEveryQueryTokenMustMatch() {
        let snapshot = ApplicationSnapshot(applications: [
            ApplicationTestSupport.makeRecord("Safari"),
            ApplicationTestSupport.makeRecord("Google Chrome")
        ])

        XCTAssertTrue(snapshot.search("safari chrome", now: now).isEmpty)
        XCTAssertTrue(snapshot.search("zzzz", now: now).isEmpty)
    }

    func testHistoryBreaksNearTies() {
        let first = ApplicationTestSupport.makeRecord(
            "Chrome",
            path: "/Applications/Chrome.app",
            bundleIdentifier: "com.example.chrome.one"
        )
        let second = ApplicationTestSupport.makeRecord(
            "Chrome",
            path: "/Applications/Chrome Copy.app",
            bundleIdentifier: "com.example.chrome.two"
        )
        let snapshot = ApplicationSnapshot(applications: [first, second])
        let history = [
            second.historyKey: LaunchHistoryEntry(launchCount: 1, lastLaunched: now)
        ]

        let results = snapshot.search("chr", history: history, now: now)

        XCTAssertEqual(results.map(\.bundleIdentifier), [second.bundleIdentifier, first.bundleIdentifier])
    }

    func testHistoryDoesNotOverrideAStrongMatch() {
        let exact = ApplicationTestSupport.makeRecord("Safari")
        let prefix = ApplicationTestSupport.makeRecord("Safari Technology Preview")
        let snapshot = ApplicationSnapshot(applications: [exact, prefix])
        let history = [
            prefix.historyKey: LaunchHistoryEntry(launchCount: 1_000, lastLaunched: now)
        ]

        let results = snapshot.search("safari", history: history, now: now)

        XCTAssertEqual(results.first?.displayName, "Safari")
    }

    func testHistoryOrdersEquallyStrongPrefixMatches() {
        let timeMachine = ApplicationTestSupport.makeRecord("Time Machine")
        let timeCalculator = ApplicationTestSupport.makeRecord("Time Calculator")
        let snapshot = ApplicationSnapshot(applications: [timeMachine, timeCalculator])
        let history = [
            timeMachine.historyKey: LaunchHistoryEntry(
                launchCount: 2,
                lastLaunched: now.addingTimeInterval(-30 * 60)
            ),
            timeCalculator.historyKey: LaunchHistoryEntry(
                launchCount: 4,
                lastLaunched: now
            )
        ]

        let results = snapshot.search("time", history: history, now: now)

        XCTAssertEqual(results.map(\.displayName), ["Time Calculator", "Time Machine"])
    }

    func testShorterPrefixWinsWhenHistoryIsEqual() {
        let timeMachine = ApplicationTestSupport.makeRecord("Time Machine")
        let timeCalculator = ApplicationTestSupport.makeRecord("Time Calculator")
        let snapshot = ApplicationSnapshot(applications: [timeCalculator, timeMachine])

        let results = snapshot.search("time", now: now)

        XCTAssertEqual(results.map(\.displayName), ["Time Machine", "Time Calculator"])
    }

    func testEmptyQueryShowsOnlyLaunchedAppsInHistoryOrder() {
        let alpha = ApplicationTestSupport.makeRecord("Alpha")
        let beta = ApplicationTestSupport.makeRecord("Beta")
        let snapshot = ApplicationSnapshot(applications: [alpha, beta])

        XCTAssertTrue(snapshot.search("", now: now).isEmpty)

        let history = [
            beta.historyKey: LaunchHistoryEntry(launchCount: 1, lastLaunched: now)
        ]
        XCTAssertEqual(snapshot.search("", history: history, now: now).map(\.displayName), ["Beta"])
    }

    func testEmptyQueryShowsAtMostFiveRecentAppsWithoutAlphabeticalFallback() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let now = base.addingTimeInterval(10)
        let apps = (0..<7).map { ApplicationTestSupport.makeRecord("App \($0)") }
        let snapshot = ApplicationSnapshot(applications: apps)
        let history = Dictionary(uniqueKeysWithValues: apps.enumerated().map { index, app in
            (app.historyKey, LaunchHistoryEntry(
                launchCount: 1,
                lastLaunched: base.addingTimeInterval(Double(index))
            ))
        })

        let results = snapshot.search("", history: history, now: now).map(\.displayName)

        XCTAssertEqual(results, ["App 6", "App 5", "App 4", "App 3", "App 2"])
        XCTAssertFalse(results.contains("App 0"))
        XCTAssertFalse(results.contains("App 1"))
    }

    func testFinderIsSearchable() {
        let finder = ApplicationTestSupport.makeRecord(
            "Finder",
            bundleIdentifier: "com.apple.finder"
        )
        let snapshot = ApplicationSnapshot(applications: [finder])

        XCTAssertEqual(snapshot.search("finder", now: now).first?.bundleIdentifier, "com.apple.finder")
        XCTAssertEqual(snapshot.search("fndr", now: now).first?.bundleIdentifier, "com.apple.finder")
    }

    func testSystemApplicationsAreSearchable() {
        let terminal = ApplicationTestSupport.makeRecord(
            "Terminal",
            path: "/System/Applications/Utilities/Terminal.app",
            bundleIdentifier: "com.apple.Terminal"
        )
        let digitalColorMeter = ApplicationTestSupport.makeRecord(
            "Digital Color Meter",
            path: "/System/Applications/Utilities/Digital Color Meter.app",
            bundleIdentifier: "com.apple.DigitalColorMeter"
        )
        let systemSettings = ApplicationTestSupport.makeRecord(
            "System Settings",
            path: "/System/Applications/System Settings.app",
            bundleIdentifier: "com.apple.systempreferences"
        )
        let snapshot = ApplicationSnapshot(applications: [
            terminal,
            digitalColorMeter,
            systemSettings
        ])

        XCTAssertEqual(snapshot.search("terminal", now: now).first?.bundleIdentifier, "com.apple.Terminal")
        XCTAssertEqual(snapshot.search("tmnl", now: now).first?.bundleIdentifier, "com.apple.Terminal")
        XCTAssertEqual(
            snapshot.search("digital color", now: now).first?.bundleIdentifier,
            "com.apple.DigitalColorMeter"
        )
        XCTAssertEqual(
            snapshot.search("color meter", now: now).first?.bundleIdentifier,
            "com.apple.DigitalColorMeter"
        )
        XCTAssertEqual(snapshot.search("settings", now: now).first?.bundleIdentifier, "com.apple.systempreferences")
    }

    func testLimitIsRespected() {
        let snapshot = ApplicationSnapshot(applications: [
            ApplicationTestSupport.makeRecord("Alpha"),
            ApplicationTestSupport.makeRecord("Alfred"),
            ApplicationTestSupport.makeRecord("Alacritty")
        ])

        XCTAssertEqual(snapshot.search("al", now: now, limit: 2).count, 2)
        XCTAssertTrue(snapshot.search("al", now: now, limit: 0).isEmpty)
    }
}
