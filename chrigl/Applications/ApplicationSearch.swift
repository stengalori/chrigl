import Foundation

/// Pure name matching and ranking for the in-memory application catalog.
nonisolated enum ApplicationSearch {
    /// How well a query matched an application name. A stronger tier always
    /// ranks above a weaker one; launch history only orders within a tier.
    enum MatchTier: Int, Comparable, Sendable {
        /// The empty-query list: no query was matched, so only history and the
        /// name tie-breaker decide the order. Ranks below any real match.
        case recent = 0
        case subsequence
        case substring
        case wordPrefixes
        case initials
        case prefix
        case exact

        static func < (lhs: MatchTier, rhs: MatchTier) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// The kind of match plus how tight it is (0...1) within that kind.
    struct Match: Sendable {
        let tier: MatchTier
        let quality: Double
    }

    /// A folded, tokenized form of one of an application's names.
    struct Field: Sendable {
        let normalized: String
        let compact: [Character]
        let initials: [Character]
        let wordStarts: Set<Int>
        let tokens: [String]

        init?(text: String) {
            let normalized = ApplicationSearch.normalizedText(text)
            guard !normalized.isEmpty else { return nil }

            let tokens = normalized.split(separator: " ").map(String.init)
            var compact: [Character] = []
            var initials: [Character] = []
            var wordStarts = Set<Int>()

            for token in tokens {
                let characters = Array(token)
                guard let first = characters.first else { continue }
                initials.append(first)
                wordStarts.insert(compact.count)
                compact.append(contentsOf: characters)
            }

            self.normalized = normalized
            self.compact = compact
            self.initials = initials
            self.wordStarts = wordStarts
            self.tokens = tokens
        }
    }

    /// A folded query split into the same shape used for matching.
    struct Query: Sendable {
        let tokens: [String]
        let compactTokens: [[Character]]
        let compact: [Character]

        init(text: String) {
            let normalized = ApplicationSearch.normalizedText(text)
            let tokens = normalized.split(separator: " ").map(String.init)

            self.tokens = tokens
            self.compactTokens = tokens.map(Array.init)
            self.compact = tokens.flatMap(Array.init)
        }

        var isEmpty: Bool { compact.isEmpty }
    }

    /// Precomputed search data for one installed application.
    struct Entry: Sendable {
        let application: InstalledApplication
        let fields: [Field]

        init(application: InstalledApplication) {
            self.application = application

            var seen = Set<String>()
            var fields: [Field] = []
            for name in [application.displayName] + application.searchableNames {
                guard let field = Field(text: name), seen.insert(field.normalized).inserted else { continue }
                fields.append(field)
            }
            self.fields = fields
        }

        func bestMatch(for query: Query) -> Match? {
            var best: Match?
            for field in fields {
                guard let match = ApplicationSearch.match(query, field: field) else { continue }
                if let best, !ApplicationSearch.isBetter(match, best) { continue }
                best = match
            }
            return best
        }
    }

    static func normalizedText(_ text: String) -> String {
        let folded = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()

        var result = ""
        var hasPendingSpace = false

        for character in folded {
            if character.isLetter || character.isNumber {
                if hasPendingSpace && !result.isEmpty {
                    result.append(" ")
                }
                result.append(character)
                hasPendingSpace = false
            } else if !result.isEmpty {
                hasPendingSpace = true
            }
        }

        return result
    }

    static func isBetter(_ lhs: Match, _ rhs: Match) -> Bool {
        if lhs.tier != rhs.tier {
            return lhs.tier > rhs.tier
        }
        return lhs.quality > rhs.quality
    }

    static func match(_ query: Query, field: Field) -> Match? {
        guard !query.isEmpty else { return nil }
        guard let subsequenceQuality = averageSubsequenceQuality(for: query, in: field) else { return nil }

        let lengthRatio = min(1, Double(query.compact.count) / Double(max(field.compact.count, 1)))

        if field.compact == query.compact {
            return Match(tier: .exact, quality: 1)
        }

        if field.compact.starts(with: query.compact) {
            return Match(tier: .prefix, quality: lengthRatio)
        }

        if field.initials.starts(with: query.compact) {
            return Match(tier: .initials, quality: lengthRatio)
        }

        let allTokensAreWordPrefixes = query.tokens.allSatisfy { queryToken in
            field.tokens.contains { fieldToken in
                fieldToken.hasPrefix(queryToken)
            }
        }
        if allTokensAreWordPrefixes {
            return Match(tier: .wordPrefixes, quality: lengthRatio)
        }

        if field.compact.contains(contiguous: query.compact) {
            return Match(tier: .substring, quality: lengthRatio)
        }

        return Match(tier: .subsequence, quality: subsequenceQuality)
    }

    static func historyScore(for entry: LaunchHistoryEntry?, now: Date) -> Double {
        guard let entry else { return 0 }

        let age = max(0, now.timeIntervalSince(entry.lastLaunched))
        let recency = exp(-age / (30 * 24 * 60 * 60))
        let frequency = 1 - exp(-Double(entry.launchCount) / 5)
        return min(1, 0.7 * recency + 0.3 * frequency)
    }

    private static func averageSubsequenceQuality(for query: Query, in field: Field) -> Double? {
        guard !query.compactTokens.isEmpty else { return nil }

        var total = 0.0
        for token in query.compactTokens {
            guard let quality = subsequenceQuality(for: token, in: field) else { return nil }
            total += quality
        }
        return total / Double(query.compactTokens.count)
    }

    /// Greedy ordered subsequence matching, rewarding word starts and consecutive characters.
    private static func subsequenceQuality(for token: [Character], in field: Field) -> Double? {
        guard !token.isEmpty else { return nil }

        var previousIndex: Int?
        var score = 0.0

        for character in token {
            let startIndex = (previousIndex ?? -1) + 1
            var matchIndex: Int?

            var index = startIndex
            while index < field.compact.count {
                if field.compact[index] == character {
                    matchIndex = index
                    break
                }
                index += 1
            }

            guard let index = matchIndex else { return nil }

            score += 1
            if index == 0 {
                score += 0.5
            }
            if field.wordStarts.contains(index) {
                score += 0.8
            }
            if let previousIndex, index == previousIndex + 1 {
                score += 0.8
            }

            previousIndex = index
        }

        // 3.1 is the maximum displayed score per character.
        return min(1, score / (Double(token.count) * 3.1))
    }
}

private extension Array where Element: Equatable {
    nonisolated func contains(contiguous needle: [Element]) -> Bool {
        guard !needle.isEmpty, needle.count <= count else { return false }

        let lastStart = count - needle.count
        for start in 0...lastStart where self[start..<(start + needle.count)].elementsEqual(needle) {
            return true
        }
        return false
    }
}
