import Foundation

/// Whether the user has answered the launch-at-login question and what they
/// chose. This is only the stored answer; the live `SMAppService` status is
/// the truth about whether the login item is actually enabled.
nonisolated enum LoginChoice: String, Codable, Equatable, Sendable {
    case undecided
    case enabled
    case disabled
}
