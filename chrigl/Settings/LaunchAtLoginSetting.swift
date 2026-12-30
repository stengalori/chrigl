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

    private let service: any LoginItemControlling

    init(service: any LoginItemControlling = SMAppServiceLoginItem()) {
        self.service = service
    }

    /// Whether the login item is actually enabled right now.
    var isEnabled: Bool { status.isEnabled }

    /// The user turned the item off in System Settings; it cannot be
    /// re-enabled from here without their approval.
    var requiresApproval: Bool { status == .requiresApproval }

    /// Reads the live login-item status. Returns true when the stored answer
    /// was reconciled against the system and should be persisted.
    func load(storedChoice: LoginChoice) async -> Bool {
        if choice == .undecided {
            choice = storedChoice
        }
        status = service.status

        // The user enabled the login item on an earlier run whose choice was
        // never stored, or the settings file was removed. Trust the system and
        // record the answer so the settings row reflects it.
        let reconciled = choice == .undecided && status.isEnabled
        if reconciled {
            choice = .enabled
        }
        return reconciled
    }

    /// Applies the user's answer to the launch-at-login setting.
    func setEnabled(_ enabled: Bool) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        if enabled {
            try? service.register()
        } else {
            try? service.unregister()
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
