import SwiftUI
import Domain
import Infrastructure

/// "Features" settings: what Comux FOLLOWS (collection) and what it SHOWS
/// (presentation), module by module and tool by tool. The two are independent:
/// hiding does not stop collection, and unfollowing does not erase data already
/// read.
///
/// Three states:
/// - **Automatic**: visible as soon as the module has something to show (a
///   configured account, a detected tool);
/// - **Show** / **Hide**: an explicit choice that survives restarts and new
///   detections.
struct FeaturesPane: View {
    let monitor: QuotaMonitor

    @Environment(\.appTheme) private var theme
    @State private var settings = AppSettings.shared
    @State private var activationError: String?

    var body: some View {
        SettingsPane(
            title: "Features",
            subtitle: "Choose what Comux tracks and what it shows. Hiding does not stop collection; stopping tracking does not erase data already read."
        ) {
            if let activationError {
                errorBanner(activationError)
            }
            modulesCard
            toolsCard(
                title: "TOOLS AND ACCOUNTS",
                descriptors: ProviderCatalog.all
            )
            sessionsCard
            advancedCard
        }
    }

    // MARK: - Modules

    private var modulesCard: some View {
        SettingsCard {
            SettingsFieldLabel(text: "MODULES")
                .padding(.bottom, 8)

            ForEach(Array(FeatureModule.allCases.enumerated()), id: \.element.id) { index, module in
                if index > 0 { SettingsRowDivider() }

                SettingsRow(title: module.title, subtitle: module.subtitle) {
                    SettingsSegmentedControl(
                        options: ModuleVisibility.allCases,
                        label: { $0.displayLabel },
                        selection: binding(moduleId: module.rawValue, fallback: module.defaultVisibility)
                    )
                }
            }
        }
    }

    // MARK: - Outils

    private func toolsCard(title: String, descriptors: [ProviderDescriptor]) -> some View {
        SettingsCard {
            SettingsFieldLabel(text: title)
                .padding(.bottom, 8)

            ForEach(Array(descriptors.enumerated()), id: \.element.id) { index, descriptor in
                if index > 0 { SettingsRowDivider() }

                SettingsRow(
                    title: descriptor.name,
                    subtitle: capabilitySummary(descriptor)
                ) {
                    HStack(spacing: 10) {
                        SettingsSegmentedControl(
                            options: ModuleVisibility.allCases,
                            label: { $0.displayLabel },
                            selection: binding(moduleId: descriptor.id, fallback: .automatic)
                        )

                        SettingsSwitch(isOn: Binding(
                            get: { settings.isFollowed(providerId: descriptor.id) },
                            set: { setFollowed($0, descriptor: descriptor) }
                        ))
                        .help("Follow this connection. Disabling it stops collection and alerts without erasing the last reading.")
                    }
                }
            }
        }
    }

    /// Readable summary of the declared capabilities: the single source, never a
    /// hand-written list in the view.
    private func capabilitySummary(_ descriptor: ProviderDescriptor) -> String {
        let labels: [(ProviderCapability, String)] = [
            (.quota, "quotas"),
            (.accounts, "accounts"),
            (.discovery, "detection"),
            (.sessions, "sessions"),
            (.history, "history"),
            (.costEstimate, "costs"),
            (.reconnect, "reconnect"),
        ]
        let names = labels.filter { descriptor.capabilities.contains($0.0) }.map(\.1)
        return names.joined(separator: " · ")
    }

    // MARK: - Sessions

    private var sessionsCard: some View {
        SettingsCard {
            SettingsFieldLabel(text: "SESSIONS")
                .padding(.bottom, 4)

            Text("Choose which tools' sessions are shown. A hidden tool is still tracked for its quotas.")
                .font(.system(size: 10, weight: .medium, design: theme.fontDesign))
                .foregroundStyle(theme.textTertiary)
                .padding(.bottom, 8)

            ForEach(Array(sessionTools.enumerated()), id: \.element.id) { index, descriptor in
                if index > 0 { SettingsRowDivider() }
                SettingsRow(title: descriptor.name, subtitle: "sessions detected locally") {
                    SettingsSegmentedControl(
                        options: ModuleVisibility.allCases,
                        label: { $0.displayLabel },
                        selection: binding(moduleId: descriptor.id, fallback: .automatic)
                    )
                }
            }

            SettingsRowDivider()

            SettingsRow(
                title: "Subagents",
                subtitle: "Count sub-agents under their main session, with a separate counter."
            ) {
                SettingsSegmentedControl(
                    options: [ModuleVisibility.visible, .hidden],
                    label: { $0.displayLabel },
                    selection: Binding(
                        get: { settings.sessionOption("subagents") },
                        set: { settings.setSessionOption($0, id: "subagents") }
                    )
                )
            }
        }
    }

    private var sessionTools: [ProviderDescriptor] {
        ProviderCatalog.all.filter { $0.capabilities.contains(.sessions) }
    }

    // MARK: - Advanced integrations

    private var advancedCard: some View {
        SettingsCard {
            SettingsFieldLabel(text: "ADVANCED INTEGRATIONS")
                .padding(.bottom, 8)

            SettingsRow(
                title: "Automatic detection",
                subtitle: "Comux detects on launch, on wake and on demand. A tool installed alone stays a suggestion; a configured or observed usage makes it visible."
            ) {
                Text("Active")
                    .font(.system(size: 11, weight: .semibold, design: theme.fontDesign))
                    .foregroundStyle(theme.textTertiary)
            }
        }
    }

    // MARK: - Actions

    private func setFollowed(_ followed: Bool, descriptor: ProviderDescriptor) {
        if followed {
            guard monitor.follow(providerId: descriptor.id) else {
                activationError = "Cannot enable \(descriptor.name): no provider could be built from the catalogue."
                return
            }
        } else {
            monitor.unfollow(providerId: descriptor.id)
        }
        activationError = nil
    }

    private func binding(moduleId: String, fallback: ModuleVisibility) -> Binding<ModuleVisibility> {
        Binding(
            get: { settings.moduleVisibility(id: moduleId, fallback: fallback) },
            set: { settings.setModuleVisibility($0, id: moduleId) }
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(theme.statusColor(for: .warning))
            Text(message)
                .font(.system(size: 11, weight: .medium, design: theme.fontDesign))
                .foregroundStyle(theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .fill(theme.glassBackground)
        )
    }
}
