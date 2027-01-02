import SwiftUI
import Domain

/// The one sentence that says which account to use first, shown under the
/// provider it is about.
struct UseFirstLine: View {
    let advice: UseFirst.Advice

    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: advice.rowId == nil ? "hourglass" : "arrow.turn.down.right")
                .font(theme.font(size: 10, weight: .bold))
                .foregroundStyle(theme.accentPrimary)
            Text(advice.sentence)
                .font(theme.font(size: 11, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .help("Advice only. Comux does not switch accounts.")
    }
}
