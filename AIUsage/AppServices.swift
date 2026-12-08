import Foundation

@MainActor
final class AppServices {
    let preferences: AppPreferences
    let store: UsageStore
    let launchAtLogin: LaunchAtLoginController
    let updateController: UpdateController
    let sharing: UsageSharingController

    init(startingUpdater: Bool = true, defaults: UserDefaults = .standard) {
        let preferences = AppPreferences(defaults: defaults)
        self.preferences = preferences
        store = UsageStore(
            refreshInterval: preferences.refreshInterval,
            trackedProviderIDs: preferences.trackedProviderIDs
        )
        sharing = UsageSharingController(store: store, preferences: preferences)
        launchAtLogin = LaunchAtLoginController()
        updateController = UpdateController(startingUpdater: startingUpdater)
    }
}
