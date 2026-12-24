import AppKit
import SwiftUI

struct DashboardView: View {
    @Bindable var store: UsageStore
    @Bindable var launchAtLogin: LaunchAtLoginController
    @Binding var usageDisplayMode: UsageDisplayMode
    @Binding var refreshInterval: RefreshIntervalOption
    let availableUpdateVersion: String?
    let isCheckingForUpdates: Bool
    var checkForUpdates: @MainActor () -> Void = {}
    var openSettings: @MainActor () -> Void = {}
    var providerOrder: [ProviderID] = ProviderID.allCases
    var resetWarningLeadTime: ResetWarningLeadTime = .defaultSelection
    var maxHeight: CGFloat?

    @Environment(\.colorScheme)
    private var colorScheme

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    var body: some View {
        // Clamp size before attaching top/bottom overlays so the header and
        // footer stay pinned to the visible popover viewport.
        DashboardContentView(
            store: store,
            usageDisplayMode: usageDisplayMode,
            providerOrder: providerOrder,
            resetWarningLeadTime: resetWarningLeadTime
        )
        .frame(width: 392)
        // Size to the provider list and scroll only once it would outgrow
        // the space the screen leaves for the panel.
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .overlay(alignment: .top) {
            header
                .accessibilitySortPriority(2)
        }
        .overlay(alignment: .bottom) {
            footer
                .accessibilitySortPriority(0)
        }
        .onAppear {
            store.setRefreshInterval(refreshInterval)
            store.start()
            launchAtLogin.synchronize()
        }
        .onChange(of: refreshInterval) { _, interval in
            store.setRefreshInterval(interval)
        }
    }

    private var header: some View {
        HStack {
            Text("AI Usage")
                .font(.headline.weight(.semibold))
                .padding(.leading, 4)
                .allowsHitTesting(false)

            Spacer()

            UsageDisplayModeControl(selection: $usageDisplayMode)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var footer: some View {
        let controlTint = UsagePalette.floatingControlGlassTint(
            for: colorScheme
        )

        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: freshnessSymbol)
                    .foregroundStyle(freshnessTint)

                Group {
                    if let updated = store.lastSuccessfulRefreshAt {
                        HStack(spacing: 3) {
                            Text("Updated")
                            Text(updated, style: .relative)
                        }
                    } else if store.lastAttemptAt != nil {
                        Text("Not updated")
                    } else {
                        Text("Waiting to refresh")
                    }
                }
                .monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(
                freshnessHasFailed
                    ? AnyShapeStyle(UsagePalette.warning)
                    : AnyShapeStyle(.secondary)
            )
            .lineLimit(1)
            .padding(.leading, 4)
            .allowsHitTesting(false)

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if let version = availableUpdateVersion {
                        Button(action: checkForUpdates) {
                            Label("Update", systemImage: "arrow.down.circle.fill")
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(UsagePalette.accent)
                        .controlSize(.small)
                        .disabled(isCheckingForUpdates)
                        .help("Update AI Usage to \(version)")
                    }

                    HStack(spacing: 0) {
                        Button {
                            store.refreshNow()
                        } label: {
                            RefreshButtonLabel(isRefreshing: isRefreshing)
                        }
                        .help(isRefreshing ? "Refreshing usage" : "Refresh now")
                        .disabled(isRefreshing)

                        Button(action: openSettings) {
                            SettingsButtonLabel()
                        }
                        .help("Settings")
                        .accessibilityLabel("Settings")
                        .accessibilityHint("Shows settings in the menu bar panel")
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 2)
                    .frame(height: 30)
                    .glassEffect(
                        reduceTransparency
                            ? .regular
                            : .regular.tint(controlTint),
                        in: .capsule
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 9)
    }

    private var freshnessHasFailed: Bool {
        store.lastSuccessfulRefreshAt == nil && store.lastAttemptAt != nil
    }

    private var freshnessSymbol: String {
        if store.lastSuccessfulRefreshAt != nil {
            return "checkmark.circle.fill"
        }
        return store.lastAttemptAt != nil
            ? "exclamationmark.triangle.fill"
            : "clock"
    }

    private var freshnessTint: Color {
        if store.lastSuccessfulRefreshAt != nil {
            return UsagePalette.success
        }
        return store.lastAttemptAt != nil ? UsagePalette.warning : .secondary
    }

    private var isRefreshing: Bool {
        store.states.values.contains(where: \.isRefreshing)
    }
}

struct SettingsButtonLabel: View {
    var body: some View {
        Image(systemName: "gearshape")
            .font(.system(size: RefreshButtonLabel.symbolSize, weight: .medium))
            .frame(width: RefreshButtonLabel.size, height: RefreshButtonLabel.size)
            .contentShape(Circle())
    }
}

struct RefreshButtonLabel: View {
    static let size: CGFloat = 28
    static let symbolSize: CGFloat = 14

    let isRefreshing: Bool

    var body: some View {
        ZStack {
            if isRefreshing {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .font(.system(size: Self.symbolSize, weight: .medium))
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        .accessibilityLabel(isRefreshing ? "Refreshing usage" : "Refresh now")
    }
}

private struct UsageDisplayModeControl: View {
    @Binding var selection: UsageDisplayMode

    @Environment(\.colorScheme)
    private var colorScheme

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    var body: some View {
        let controlTint = UsagePalette.floatingControlGlassTint(
            for: colorScheme
        )

        HStack(spacing: 2) {
            ForEach(UsageDisplayMode.allCases) { mode in
                let isSelected = selection == mode
                Button {
                    selection = mode
                } label: {
                    Text(mode.title)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(
                            isSelected
                                ? AnyShapeStyle(Color.white)
                                : AnyShapeStyle(.primary.opacity(0.82))
                        )
                        .frame(width: 50, height: 20)
                        .background(
                            isSelected
                                ? AnyShapeStyle(UsagePalette.accent)
                                : AnyShapeStyle(.clear),
                            in: .capsule
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .glassEffect(
            reduceTransparency ? .regular : .regular.tint(controlTint),
            in: .capsule
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usage numbers")
        .accessibilityHint(
            "Choose whether percentages show usage left or used"
        )
    }
}

struct DashboardContentView: View {
    @Bindable var store: UsageStore
    let usageDisplayMode: UsageDisplayMode
    var providerOrder: [ProviderID] = ProviderID.allCases
    var resetWarningLeadTime: ResetWarningLeadTime = .defaultSelection

    var body: some View {
        providerRows
            .accessibilitySortPriority(1)
    }

    @ViewBuilder
    private var providerRows: some View {
        if visibleProviders.count > 2 {
            ScrollView {
                providerRowsContent
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .all)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.65),
                            .init(color: .black, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 46)
                    Color.black
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .clear, location: 0.35),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 44)
                }
            }
        } else {
            providerRowsContent
        }
    }

    private var providerRowsContent: some View {
        LazyVStack(spacing: 9) {
            ForEach(visibleProviders) { provider in
                if let state = store.states[provider] {
                    ProviderSectionView(
                        state: state,
                        displayMode: usageDisplayMode,
                        resetWarningInterval: resetWarningLeadTime.interval
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 46)
        .padding(.bottom, 44)
    }

    private var visibleProviders: [ProviderID] {
        providerOrder.filter(store.isProviderVisibleInDashboard)
    }
}
