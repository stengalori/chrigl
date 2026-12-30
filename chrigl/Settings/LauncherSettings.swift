import Foundation
import Observation

/// Owns the launcher's persisted settings and first-run onboarding state. The
/// launch-at-login logic itself lives in `LaunchAtLoginSetting`.
@MainActor
@Observable
final class LauncherSettings {
    private(set) var hasEnteredSettings = false
    /// True while the first-run info card is still due to be shown. It is
    /// separate from `hasEnteredSettings` so the very render that shows the
    /// card still sees it as pending; it is consumed after that frame.
    private(set) var cardPending = true

    let launchAtLogin: LaunchAtLoginSetting
    let homeApplications: HomeApplicationsSetting

    private let store: SettingsStore

    init(
        store: SettingsStore = SettingsStore(),
        service: any LoginItemControlling = SMAppServiceLoginItem(),
        homeApplicationsAccess: any HomeApplicationsAccessing = SystemHomeApplicationsAccess()
    ) {
        self.store = store
        self.launchAtLogin = LaunchAtLoginSetting(service: service)
        self.homeApplications = HomeApplicationsSetting(access: homeApplicationsAccess)
    }

    /// Reads the stored settings and the live login-item status. Called every
    /// time the launcher is shown so a change made in System Settings is seen.
    func load() async {
        let stored = await store.load()
        if !hasEnteredSettings {
            hasEnteredSettings = stored.hasEnteredSettings
            cardPending = !stored.hasEnteredSettings
        }
        if await launchAtLogin.load(storedChoice: stored.loginChoice) == .reconciled {
            await persist()
        }
        await homeApplications.load()
    }

    /// Applies the user's answer to the launch-at-login setting.
    func setEnabled(_ enabled: Bool) async {
        await launchAtLogin.setEnabled(enabled)
        await persist()
    }

    /// Retires the first-run info card and records that the user has entered
    /// the settings namespace. Called after the frame that rendered the card,
    /// so the card is visible exactly once.
    func consumeInfoCard() async {
        guard cardPending else { return }
        cardPending = false
        hasEnteredSettings = true
        await persist()
    }

    private func persist() async {
        try? await store.save(
            StoredSettings(loginChoice: launchAtLogin.choice, hasEnteredSettings: hasEnteredSettings)
        )
    }
}
