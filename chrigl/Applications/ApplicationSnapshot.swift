import Foundation

/// An immutable, search-ready view of the installed applications.
nonisolated struct ApplicationSnapshot: Sendable {
    let applications: [InstalledApplication]
    let generatedAt: Date
    private let entries: [ApplicationSearch.Entry]

    init(applications: [InstalledApplication], generatedAt: Date = Date()) {
        self.applications = applications
        self.generatedAt = generatedAt
        self.entries = applications.map(ApplicationSearch.Entry.init(application:))
    }

    static let recentLimit = 5

    func search(
        _ query: String,
        history: [String: LaunchHistoryEntry] = [:],
        now: Date = Date(),
        limit: Int = 20
    ) -> [InstalledApplication] {
        guard limit > 0 else { return [] }

        let query = ApplicationSearch.Query(text: query)

        if query.isEmpty {
            return entries
                .compactMap { entry -> Candidate? in
                    guard let historyEntry = history[entry.application.historyKey] else { return nil }
                    return Candidate(
                        application: entry.application,
                        matchScore: 0,
                        totalScore: ApplicationSearch.historyScore(for: historyEntry, now: now)
                    )
                }
                .sorted(by: isOrderedBefore)
                .prefix(min(limit, Self.recentLimit))
                .map(\.application)
        }

        return entries
            .compactMap { entry -> Candidate? in
                guard let matchScore = entry.bestScore(for: query) else { return nil }
                let historyScore = ApplicationSearch.historyScore(for: history[entry.application.historyKey], now: now)
                return Candidate(
                    application: entry.application,
                    matchScore: matchScore,
                    totalScore: matchScore + ApplicationSearch.historyBonus * historyScore
                )
            }
            .sorted(by: isOrderedBefore)
            .prefix(limit)
            .map(\.application)
    }

    private struct Candidate {
        let application: InstalledApplication
        let matchScore: Double
        let totalScore: Double
    }

    private func isOrderedBefore(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.totalScore != rhs.totalScore {
            return lhs.totalScore > rhs.totalScore
        }
        if lhs.matchScore != rhs.matchScore {
            return lhs.matchScore > rhs.matchScore
        }

        let nameOrder = lhs.application.displayName.localizedStandardCompare(rhs.application.displayName)
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        return lhs.application.bundleURL.path < rhs.application.bundleURL.path
    }
}
