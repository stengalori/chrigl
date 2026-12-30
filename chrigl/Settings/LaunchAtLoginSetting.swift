import Foundation
import Observation

/// Owns the launch-at-login setting: the user's stored answer and the live
/// `SMAppService` status. The live status — not the stored choice — decides
/// whether the login item is effectively on, so a change made in System
/// Settings is always reflected.
@MainActor
@Observable
final class LaunchAtLoginSetting {
    private(set) var choice: LoginChoice = .undecided
    private(set) var status: LoginItemStatus = .notRegistered
    private(set) var isWorking = false
    /// The last registration error, if the system refused the change. The
    /// logged-in state itself is still read from `status`.
    private(set) var lastError: Error?

    private let service: any LoginItemControlling

    init(service: any LoginItemControlling = SMAppServiceLoginItem()) {
        self.service = service
    }

    /// Whether the login item is actually enabled right now.
    var isEnabled: Bool { status.isEnabled }

    /// The user turned the item off in System Settings; it cannot be
    /// re-enabled from here without their approval.
    var requiresApproval: Bool { status == .requiresApproval }

    /// The outcome of reading the live login-item status against the stored
    /// answer.
    enum LoadOutcome: Equatable, Sendable {
        /// The stored answer and the system agree; nothing to persist.
        case consistent
        /// The system said the item is enabled but nothing was stored; the
        /// reconciled answer should be persisted.
        case reconciled
    }

    /// Reads the live login-item status. When the system says the item is
    /// enabled but the stored answer is undecided, the answer is reconciled
    /// and the caller should persist it.
    func load(storedChoice: LoginChoice) async -> LoadOutcome {
        if choice == .undecided {
            choice = storedChoice
        }
        status = service.status

        // The user enabled the login item on an earlier run whose choice was
        // never stored, or the settings file was removed. Trust the system and
        // record the answer so the settings row reflects it.
        guard choice == .undecided, status.isEnabled else {
            return .consistent
        }
        choice = .enabled
        return .reconciled
    }

    /// Applies the user's answer to the launch-at-login setting.
    func setEnabled(_ enabled: Bool) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        lastError = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            lastError = error
        }

        status = service.status

        // Record the user's intent. Whether the setting is effectively on is
        // still read from the live status: a registration that needs approval
        // shows as off with the approval hint.
        choice = enabled ? .enabled : .disabled
    }

    func openSystemSettingsLoginItems() {
        service.openSystemSettingsLoginItems()
    }
}
