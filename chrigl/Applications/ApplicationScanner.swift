import Darwin
import Foundation

/// Walks the configured application sources and validates application bundles.
actor ApplicationScanner {
    private enum ScanError: LocalizedError {
        case notADirectory(String)
        case enumerationFailed(String)

        var errorDescription: String? {
            switch self {
            case let .notADirectory(path):
                return "Not a directory: \(path)"
            case let .enumerationFailed(path):
                return "Could not enumerate: \(path)"
            }
        }
    }

    private var sources: [ApplicationSource]
    private let beforeScan: (@Sendable () async -> Void)?

    init(
        sources: [ApplicationSource] = ApplicationScanner.defaultDirectorySources,
        beforeScan: (@Sendable () async -> Void)? = nil
    ) {
        self.sources = ApplicationScanner.canonicalSources(sources)
        self.beforeScan = beforeScan
    }

    /// Replaces the configured sources, for example when the user grants
    /// access to `~/Applications`.
    func setSources(_ sources: [ApplicationSource]) {
        self.sources = ApplicationScanner.canonicalSources(sources)
    }

    /// The applications folders every user can see, without the user's
    /// `~/Applications` (which needs a sandbox grant; see `HomeApplicationsAccess`)
    /// or curated system applications.
    static var defaultDirectorySources: [ApplicationSource] {
        let fileManager = FileManager.default
        var roots: [URL] = [
            URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        ]

        if let local = fileManager.urls(for: .applicationDirectory, in: .localDomainMask).first {
            roots.append(local)
        }

        return roots.map(ApplicationSource.directory)
    }

    /// The user's real home folder. App Sandbox redirects FileManager's
    /// user-domain directories into the container, so this resolves the home
    /// path from the account database instead.
    static func userHomeDirectory() -> URL? {
        guard let passwordEntry = getpwuid(getuid()), let homePath = passwordEntry.pointee.pw_dir else {
            return nil
        }
        return URL(fileURLWithPath: String(cString: homePath), isDirectory: true)
    }

    /// Scans every configured source. Cancellation stops the scan without publishing a partial result.
    func scan() async throws -> [ApplicationSourceScan] {
        if let beforeScan {
            await beforeScan()
        }

        var results: [ApplicationSourceScan] = []

        for source in sources {
            try Task.checkCancellation()

            let result: ApplicationSourceScan
            switch source {
            case let .directory(root):
                result = scan(directory: root, source: source)
            case let .bundle(url, expectedBundleIdentifier, aliases):
                let applications = makeApplication(
                    at: url,
                    expectedBundleIdentifier: expectedBundleIdentifier,
                    aliases: aliases
                ).map { [$0] } ?? []
                result = ApplicationSourceScan(
                    source: source,
                    applications: applications,
                    failureDescription: nil
                )
            }

            try Task.checkCancellation()
            results.append(result)
        }

        return results
    }

    private func scan(directory root: URL, source: ApplicationSource) -> ApplicationSourceScan {
        switch directoryState(at: root) {
        case .missing:
            return ApplicationSourceScan(source: source, applications: [], failureDescription: nil)
        case .notDirectory:
            return failureScan(
                source: source,
                error: ScanError.notADirectory(root.path),
                root: root
            )
        case .directory:
            break
        }

        return scanDirectoryContents(at: root, source: source)
    }

    private enum DirectoryState {
        case missing
        case directory
        case notDirectory
    }

    private func directoryState(at root: URL) -> DirectoryState {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
            return .missing
        }
        return isDirectory.boolValue ? .directory : .notDirectory
    }

    private func scanDirectoryContents(at root: URL, source: ApplicationSource) -> ApplicationSourceScan {
        let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        var enumerationError: String?

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, error in
                if enumerationError == nil {
                    enumerationError = "\(url.path): \(error.localizedDescription)"
                }
                return true
            }
        ) else {
            return failureScan(source: source, error: ScanError.enumerationFailed(root.path), root: root)
        }

        var (applications, cancelled) = collectApplications(
            from: enumerator,
            resourceKeys: Set(resourceKeys)
        )

        if cancelled {
            return ApplicationSourceScan(source: source, applications: nil, failureDescription: "Cancelled")
        }
        if let enumerationError {
            return ApplicationSourceScan(source: source, applications: nil, failureDescription: enumerationError)
        }

        applications.sort(by: Self.applicationOrder)
        return ApplicationSourceScan(source: source, applications: applications, failureDescription: nil)
    }

    private func collectApplications(
        from enumerator: FileManager.DirectoryEnumerator,
        resourceKeys: Set<URLResourceKey>
    ) -> (applications: [InstalledApplication], cancelled: Bool) {
        var applications: [InstalledApplication] = []
        var seenPaths = Set<String>()

        for case let url as URL in enumerator {
            if Task.isCancelled {
                return (applications, true)
            }
            guard url.pathExtension.lowercased() == "app" else { continue }

            // `.app` is a package, so the enumerator normally does not descend into it.
            // Calling this as well protects against unusual folder layouts.
            enumerator.skipDescendants()

            guard let values = try? url.resourceValues(forKeys: resourceKeys),
                  values.isSymbolicLink != true,
                  values.isDirectory == true,
                  let application = makeApplication(at: url)
            else {
                continue
            }

            guard seenPaths.insert(application.bundleURL.path).inserted else { continue }
            applications.append(application)
        }

        return (applications, false)
    }

    private func failureScan(
        source: ApplicationSource,
        error: LocalizedError,
        root: URL
    ) -> ApplicationSourceScan {
        ApplicationSourceScan(
            source: source,
            applications: nil,
            failureDescription: error.localizedDescription
        )
    }

    private static func applicationOrder(
        _ lhs: InstalledApplication,
        _ rhs: InstalledApplication
    ) -> Bool {
        let nameOrder = lhs.displayName.localizedStandardCompare(rhs.displayName)
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        return lhs.bundleURL.path < rhs.bundleURL.path
    }

    private func makeApplication(
        at url: URL,
        expectedBundleIdentifier: String? = nil,
        aliases: [String] = []
    ) -> InstalledApplication? {
        let bundleURL = url.resolvingSymlinksInPath().standardizedFileURL

        guard let bundle = Bundle(url: bundleURL),
              let info = bundle.infoDictionary,
              let executableName = info["CFBundleExecutable"] as? String,
              !executableName.isEmpty,
              let executableURL = bundle.executableURL
        else {
            return nil
        }

        // A malformed Info.plist must not be able to point the application's
        // executable at a file outside the bundle. Resolve directory symlinks
        // before checking containment as well.
        let bundlePrefix = bundleURL.path.hasSuffix("/") ? bundleURL.path : bundleURL.path + "/"
        let resolvedExecutableURL = executableURL.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedExecutableURL.path.hasPrefix(bundlePrefix) else { return nil }

        guard let executableValues = try? executableURL.resourceValues(
            forKeys: [.isRegularFileKey, .isExecutableKey, .isSymbolicLinkKey]
        ),
        executableValues.isRegularFile == true,
        executableValues.isExecutable == true,
        executableValues.isSymbolicLink != true
        else {
            return nil
        }

        let bundleIdentifier = Self.nonEmptyString(bundle.bundleIdentifier)
            ?? Self.nonEmptyString(info["CFBundleIdentifier"])

        if let expectedBundleIdentifier, bundleIdentifier != expectedBundleIdentifier {
            return nil
        }

        let displayName = Self.displayName(for: bundle, info: info, bundleURL: bundleURL)
        return InstalledApplication(
            bundleURL: bundleURL,
            displayName: displayName,
            bundleIdentifier: bundleIdentifier,
            searchableNames: Self.searchableNames(
                for: bundle,
                info: info,
                bundleURL: bundleURL,
                displayName: displayName,
                aliases: aliases
            )
        )
    }

    private static func displayName(
        for bundle: Bundle,
        info: [String: Any],
        bundleURL: URL
    ) -> String {
        let localizedInfo = bundle.localizedInfoDictionary ?? [:]
        let fileName = bundleURL.deletingPathExtension().lastPathComponent

        return Self.nonEmptyString(localizedInfo["CFBundleDisplayName"])
            ?? Self.nonEmptyString(localizedInfo["CFBundleName"])
            ?? Self.nonEmptyString(info["CFBundleDisplayName"])
            ?? Self.nonEmptyString(info["CFBundleName"])
            ?? fileName
    }

    private static func searchableNames(
        for bundle: Bundle,
        info: [String: Any],
        bundleURL: URL,
        displayName: String,
        aliases: [String]
    ) -> [String] {
        let localizedInfo = bundle.localizedInfoDictionary ?? [:]
        let fileName = bundleURL.deletingPathExtension().lastPathComponent

        let candidates: [String?] = [
            displayName,
            fileName,
            Self.nonEmptyString(localizedInfo["CFBundleName"]),
            Self.nonEmptyString(info["CFBundleDisplayName"]),
            Self.nonEmptyString(info["CFBundleName"])
        ] + aliases.map(Optional.some)

        var searchableNames: [String] = []
        var seenNames = Set<String>()
        for candidate in candidates {
            guard let candidate, seenNames.insert(candidate).inserted else { continue }
            searchableNames.append(candidate)
        }
        return searchableNames
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func canonicalSources(_ sources: [ApplicationSource]) -> [ApplicationSource] {
        var seen = Set<ApplicationSource>()

        return sources
            .map { source in
                switch source {
                case let .directory(url):
                    return ApplicationSource.directory(url.resolvingSymlinksInPath().standardizedFileURL)
                case let .bundle(url, expectedBundleIdentifier, aliases):
                    return ApplicationSource.bundle(
                        url.resolvingSymlinksInPath().standardizedFileURL,
                        expectedBundleIdentifier: expectedBundleIdentifier,
                        aliases: aliases
                    )
                }
            }
            .filter { seen.insert($0).inserted }
    }
}

extension URL {
    /// Whether this URL is the given root or lives underneath it.
    nonisolated func isContained(in root: URL) -> Bool {
        let path = standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        if path == rootPath { return true }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return path.hasPrefix(prefix)
    }
}
