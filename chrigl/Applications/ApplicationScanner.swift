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

    private let sources: [ApplicationSource]
    private let beforeScan: (@Sendable () async -> Void)?

    init(
        sources: [ApplicationSource] = ApplicationScanner.defaultDirectorySources,
        beforeScan: (@Sendable () async -> Void)? = nil
    ) {
        self.sources = ApplicationScanner.canonicalSources(sources)
        self.beforeScan = beforeScan
    }

    /// The user-facing Applications folders, without curated system applications.
    static var defaultDirectorySources: [ApplicationSource] {
        let fileManager = FileManager.default
        var roots: [URL] = [
            URL(fileURLWithPath: "/System/Applications", isDirectory: true)
        ]

        if let local = fileManager.urls(for: .applicationDirectory, in: .localDomainMask).first {
            roots.append(local)
        }

        // For some account setups FileManager's user-domain application directory
        // is not the classic ~/Applications, so resolve the home folder from the
        // account database and append Applications. The app is unsandboxed, so
        // reading the real home folder needs no grant.
        if let home = userHomeDirectory() {
            roots.append(home.appendingPathComponent("Applications", isDirectory: true))
        }

        return roots.map(ApplicationSource.directory)
    }

    /// The user's home folder from the account database (`getpwuid`), used to locate
    /// `~/Applications`. This is the only Darwin C-API call in the app.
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
                let applications = InstalledApplicationFactory.makeApplication(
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
                error: ScanError.notADirectory(root.path)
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
            return failureScan(source: source, error: ScanError.enumerationFailed(root.path))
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
                  let application = InstalledApplicationFactory.makeApplication(at: url)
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
        error: LocalizedError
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
