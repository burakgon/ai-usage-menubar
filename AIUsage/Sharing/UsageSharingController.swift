import Foundation
import Observation

/// Keeps the shared reading current while "Share with other apps" is on:
/// written after every refresh and preference change, removed when sharing
/// goes off or AI Usage quits. Nothing else is written, and the file never
/// holds a token.
@MainActor
@Observable
final class UsageSharingController {
    /// The last write or removal that failed, until one succeeds.
    private(set) var failure: Failure?

    struct Failure: Equatable {
        /// Short enough for the Settings line.
        let summary: String
        /// The system's reason, shown on hover.
        let reason: String
    }

    var fileURL: URL { file.url }

    private let store: UsageStore
    private let preferences: AppPreferences
    private let file: any UsageShareFileStoring
    private let appVersion: String
    private let dateProvider: any DateProviding
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var written: UsageShareDocument.Content?
    /// A file can be left over from a run that ended without `stop()`, so
    /// the first look with sharing off removes it.
    @ObservationIgnored private var mayHaveFile = true

    init(
        store: UsageStore,
        preferences: AppPreferences,
        file: any UsageShareFileStoring = UsageShareFile(),
        appVersion: String = UsageSharingController.bundleVersion,
        dateProvider: any DateProviding = SystemDateProvider()
    ) {
        self.store = store
        self.preferences = preferences
        self.file = file
        self.appVersion = appVersion
        self.dateProvider = dateProvider
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        track()
    }

    /// Removes the file: a reading nobody updates shouldn't outlive the app.
    func stop() {
        guard isStarted else { return }
        isStarted = false
        removeFile()
    }

    private func track() {
        guard isStarted else { return }
        let content = withObservationTracking {
            currentContent()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.track()
            }
        }
        apply(content)
    }

    /// `.none` while sharing is off; `.waiting` until the first refresh has
    /// finished, so the file never lists tools that turn out not to be
    /// installed.
    private enum Desired {
        case none
        case waiting
        case content(UsageShareDocument.Content)
    }

    private func currentContent() -> Desired {
        guard preferences.isUsageSharingEnabled else { return .none }
        guard let lastRefreshAt = store.lastAttemptAt else { return .waiting }
        let providers = preferences.providerOrder
            .filter(store.isProviderVisibleInDashboard)
            .compactMap { store.states[$0] }
        let menuBar = Dictionary(
            preferences.menuBarProviderConfigurations.map {
                ($0.provider, Set($0.metrics.compactMap(\.quotaKind)))
            },
            uniquingKeysWith: { first, _ in first }
        )
        return .content(UsageShareDocument.Content(
            providers: providers,
            menuBar: menuBar,
            lastRefreshAt: lastRefreshAt,
            refreshInterval: preferences.refreshInterval,
            displayMode: preferences.usageDisplayMode,
            appVersion: appVersion,
            now: dateProvider.now()
        ))
    }

    private func apply(_ desired: Desired) {
        switch desired {
        case .none:
            removeFile()
        case .waiting:
            break
        case .content(let content):
            guard content != written else { return }
            write(content)
        }
    }

    private func write(_ content: UsageShareDocument.Content) {
        do {
            let document = UsageShareDocument(
                generatedAt: dateProvider.now(),
                content: content
            )
            try file.write(try document.encodedText())
            written = content
            mayHaveFile = true
            if failure != nil { failure = nil }
        } catch {
            written = nil
            failure = Failure(
                summary: "Couldn't save the shared file",
                reason: error.localizedDescription
            )
        }
    }

    private func removeFile() {
        written = nil
        if failure != nil { failure = nil }
        guard mayHaveFile else { return }
        do {
            try file.remove()
            mayHaveFile = false
        } catch {
            failure = Failure(
                summary: "Couldn't remove the shared file",
                reason: error.localizedDescription
            )
        }
    }

    nonisolated static var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "unknown"
    }
}
