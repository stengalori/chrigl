import Foundation

/// Values the surface shows for the launch-at-login setting row.
nonisolated struct LoginSettingValues: Equatable, Sendable {
    /// The state-dependent action caption, e.g. "Enable launch at login".
    let caption: String
    /// The login item needs approval in System Settings; takes precedence
    /// over the action caption.
    let requiresApproval: Bool

    /// The one place the launch-at-login caption is decided.
    static func from(status: LoginItemStatus, isEnabled: Bool) -> LoginSettingValues {
        if status == .requiresApproval {
            return .needsApproval
        }
        return isEnabled ? .enabled : .disabled
    }
}

extension LoginSettingValues {
    static let enabled = LoginSettingValues(caption: "Disable launch at login", requiresApproval: false)
    static let disabled = LoginSettingValues(caption: "Enable launch at login", requiresApproval: false)
    static let needsApproval = LoginSettingValues(
        caption: "Enable launch at login in System Settings",
        requiresApproval: true
    )
}
