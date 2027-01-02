import SwiftUI
import Domain
import Infrastructure

/// Kimi settings: paste the `kimi-auth` value Comux reads the quota with.
struct KimiConfigCard: View {
    let monitor: QuotaMonitor

    @State private var settings = AppSettings.shared
    @Environment(\.appTheme) private var theme

    @State private var pastedValue = ""
    @State private var hasStored = false

    var body: some View {
        SettingsCard {
            SettingsFieldLabel(text: "KIMI SIGN-IN")
                .padding(.bottom, 8)
            kimiConfigForm
        }
        .onAppear { hasStored = settings.kimi.hasKimiAuth() }
    }

    private var kimiConfigForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign in at kimi.com, copy the value of the kimi-auth cookie and paste it here. "
                + "Comux keeps it in your Keychain and sends it to kimi.com only. "
                + "KIMI_AUTH_TOKEN, when set, comes first.")
                .font(theme.font(size: 11, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            SecureField("kimi-auth value", text: $pastedValue)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Save and read quota") {
                    settings.kimi.saveKimiAuth(pastedValue)
                    pastedValue = ""
                    hasStored = settings.kimi.hasKimiAuth()
                    Task { await monitor.refresh(providerId: "kimi") }
                }
                .disabled(pastedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                if hasStored {
                    Button("Remove", role: .destructive) {
                        settings.kimi.deleteKimiAuth()
                        hasStored = false
                    }
                }
            }

            if hasStored {
                Text("A value is stored.")
                    .font(theme.font(size: 10, weight: .medium))
                    .foregroundStyle(theme.statusHealthy)
            }
        }
    }
}
