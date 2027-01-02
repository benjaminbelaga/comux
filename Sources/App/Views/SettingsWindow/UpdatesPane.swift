import SwiftUI
import Domain
import Infrastructure

/// Updates pane. Comux does not update itself: the pane says how to get the next
/// version. Builds made with `ENABLE_SPARKLE` show the automatic controls instead.
struct UpdatesPane: View {
    @Environment(\.appTheme) private var theme
    @State private var settings = AppSettings.shared

    #if ENABLE_SPARKLE
    @Environment(\.sparkleUpdater) private var sparkleUpdater
    #endif

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        SettingsPane(
            title: "Updates",
            subtitle: "You're on version \(appVersion)."
        ) {
            #if ENABLE_SPARKLE
            if sparkleUpdater?.isAvailable == true {
                sparkleContent
            } else {
                unavailableCard
            }
            #else
            unavailableCard
            #endif
        }
    }

    private static let releases = URL(string: "https://github.com/benjaminbelaga/comux/releases/latest")!

    private var unavailableCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Comux does not update itself.")
                    .font(.system(size: 12, weight: .semibold, design: theme.fontDesign))
                    .foregroundStyle(theme.textPrimary)
                Text("With Homebrew, run: brew upgrade comux")
                    .textSelection(.enabled)
                Link("Or download the latest version", destination: Self.releases)
                    .foregroundStyle(theme.accentPrimary)
            }
            .font(.system(size: 11, weight: .medium, design: theme.fontDesign))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    #if ENABLE_SPARKLE
    @ViewBuilder
    private var sparkleContent: some View {
        SettingsCard {
            SettingsRow(
                title: "Check Automatically",
                subtitle: "Look for new versions in the background."
            ) {
                SettingsSwitch(isOn: Binding(
                    get: { sparkleUpdater?.automaticallyChecksForUpdates ?? true },
                    set: { sparkleUpdater?.automaticallyChecksForUpdates = $0 }
                ))
            }

            SettingsRowDivider()

            SettingsRow(
                title: "Include Beta Versions",
                subtitle: "Get early access to new features."
            ) {
                SettingsSwitch(isOn: $settings.receiveBetaUpdates)
            }
        }

        SettingsCard {
            SettingsRow(
                title: "Check for Updates",
                subtitle: lastCheckText
            ) {
                Button {
                    sparkleUpdater?.checkForUpdates()
                } label: {
                    HStack(spacing: 6) {
                        if sparkleUpdater?.isCheckingForUpdates == true {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }

                        Text(sparkleUpdater?.isCheckingForUpdates == true ? "Checking..." : "Check Now")
                            .font(.system(size: 11, weight: .semibold, design: theme.fontDesign))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(theme.accentGradient))
                }
                .buttonStyle(.plain)
                .disabled(sparkleUpdater?.canCheckForUpdates != true || sparkleUpdater?.isCheckingForUpdates == true)
                .opacity(sparkleUpdater?.canCheckForUpdates == true ? 1 : 0.6)
            }
        }
    }

    private var lastCheckText: String {
        if let lastCheck = sparkleUpdater?.lastUpdateCheckDate {
            "Last checked: \(lastCheck.formatted(date: .abbreviated, time: .shortened))"
        } else {
            "Not checked yet"
        }
    }
    #endif
}
