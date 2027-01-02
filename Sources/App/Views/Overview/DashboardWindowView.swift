import SwiftUI
import Domain
import Infrastructure

/// The standalone Comux Dashboard window root.
///
/// It wraps the overview data in a themed, scrolling, bounded surface: one
/// window, always on screen, readable in every theme.
struct DashboardWindowView: View {
    let providers: [any AIProvider]
    @Bindable var settings: AppSettings
    /// Removes a whole provider from Comux; account-scoped rows use the
    /// catalogue's account removal instead.
    var onRemoveProvider: ((String) -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            theme.backgroundGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header

                GeometryReader { geometry in
                    ScrollView(.vertical, showsIndicators: true) {
                        content(sideBySide: geometry.size.width >= DashboardWindowLayout.sideBySideWidth)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(
            minWidth: DashboardWindowLayout.minWidth,
            idealWidth: DashboardWindowLayout.idealWidth,
            minHeight: DashboardWindowLayout.minHeight,
            idealHeight: DashboardWindowLayout.idealHeight
        )
    }

    /// Accounts on the left and the week of resets on the right; one above the
    /// other when the window is narrow.
    @ViewBuilder
    private func content(sideBySide: Bool) -> some View {
        let layout = sideBySide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            : AnyLayout(VStackLayout(spacing: 16))
        layout {
            OverviewDashboardView(
                providers: providers,
                settings: settings,
                onRemoveProvider: onRemoveProvider,
                rendersAccountCatalog: false,
                offersCalendar: false
            )
            .frame(maxWidth: .infinity)
            ResetCalendarView(week: ResetCalendar.week(
                rows: OverviewBuilder.build(providers: providers),
                now: Date()
            ))
            .frame(width: sideBySide ? DashboardWindowLayout.calendarWidth : nil)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(theme.font(size: 13, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
            Text("Comux Dashboard")
                .font(theme.font(size: 13, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.glassBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.glassBorder)
                .frame(height: 1)
        }
    }
}

/// Bounded geometry for the Dashboard window: comfortably large on a desktop,
/// always smaller than the smallest laptop screen, and never derived from the
/// number of accounts (the previous window grew with its content).
enum DashboardWindowLayout {
    static let minWidth: CGFloat = 720
    static let idealWidth: CGFloat = 1040
    static let minHeight: CGFloat = 520
    static let idealHeight: CGFloat = 760
    static let sideBySideWidth: CGFloat = 900
    static let calendarWidth: CGFloat = 380
}
