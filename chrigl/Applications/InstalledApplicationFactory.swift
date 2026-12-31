import Foundation

/// Turns a bundle URL into an `InstalledApplication`, applying the validation
/// shared by directory scanning and Spotlight discovery: a readable
/// `Info.plist`, an executable inside the bundle, and an optional expected
/// bundle identifier.
nonisolated enum InstalledApplicationFactory {
    static func makeApplication(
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

        let bundleIdentifier = nonEmptyString(bundle.bundleIdentifier)
            ?? nonEmptyString(info["CFBundleIdentifier"])

        if let expectedBundleIdentifier, bundleIdentifier != expectedBundleIdentifier {
            return nil
        }

        let displayName = displayName(for: bundle, info: info, bundleURL: bundleURL)
        return InstalledApplication(
            bundleURL: bundleURL,
            displayName: displayName,
            bundleIdentifier: bundleIdentifier,
            searchableNames: searchableNames(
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

        return nonEmptyString(localizedInfo["CFBundleDisplayName"])
            ?? nonEmptyString(localizedInfo["CFBundleName"])
            ?? nonEmptyString(info["CFBundleDisplayName"])
            ?? nonEmptyString(info["CFBundleName"])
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
            nonEmptyString(localizedInfo["CFBundleName"]),
            nonEmptyString(info["CFBundleDisplayName"]),
            nonEmptyString(info["CFBundleName"])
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
}
