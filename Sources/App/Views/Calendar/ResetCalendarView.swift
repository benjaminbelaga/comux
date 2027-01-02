import SwiftUI
import Domain

/// One 7-day calendar of the resets of every account.
struct ResetCalendarView: View {
    let week: ResetCalendar.Week
    /// Set when the calendar replaces the list inside the popover.
    var onClose: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if week.isEmpty {
                Text("No reset date yet. Comux shows one as soon as a provider reports it.")
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                strip
                ForEach(week.days.filter { !$0.events.isEmpty }) { day in
                    section(title(for: day.id), events: day.events, format: "HH:mm")
                }
                if !week.later.isEmpty {
                    section("Later", events: week.later, format: "d MMM")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardGradient))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.glassBorder, lineWidth: 1))
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Resets, next 7 days")
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text("When each account gets its quota back.")
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 8)
            if let onClose {
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    /// The week at a glance: one cell per day with the number of resets.
    private var strip: some View {
        HStack(spacing: 4) {
            ForEach(Array(week.days.enumerated()), id: \.element.id) { index, day in
                let count = day.events.count
                VStack(spacing: 2) {
                    Text(Self.format(day.id, "EEE"))
                        .font(theme.font(size: 9, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    Text(Self.format(day.id, "d"))
                        .font(theme.font(size: 12, weight: index == 0 ? .bold : .medium))
                        .foregroundStyle(theme.textPrimary)
                    Text(count == 0 ? " " : "\(count)")
                        .font(theme.font(size: 10, weight: .bold))
                        .foregroundStyle(theme.accentPrimary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(theme.glassBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(index == 0 ? theme.accentPrimary : theme.glassBorder, lineWidth: 1)
                )
                .help(count == 1 ? "1 reset" : "\(count) resets")
            }
        }
    }

    private func section(_ title: String, events: [ResetCalendar.Event], format: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(theme.font(size: 11, weight: .bold))
                .foregroundStyle(theme.textSecondary)
            ForEach(events) { event in
                row(event, format: format)
            }
        }
    }

    private func row(_ event: ResetCalendar.Event, format: String) -> some View {
        HStack(spacing: 8) {
            Text(Self.format(event.date, format))
                .font(theme.font(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .frame(width: 42, alignment: .leading)
            ProviderIconView(providerId: event.providerId, size: 16, showGlow: false)
            Text([event.providerName, event.accountLabel].compactMap { $0 }.joined(separator: " · "))
                .font(theme.font(size: 11, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(event.windows)
                .font(theme.font(size: 10))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let percent = event.percentRemaining {
                Text("\(Int(percent.rounded()))% left")
                    .font(theme.font(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.statusColor(for: QuotaStatus.from(percentRemaining: percent)))
                    .fixedSize()
            } else {
                Text("old reading")
                    .font(theme.font(size: 10))
                    .foregroundStyle(theme.textTertiary)
                    .fixedSize()
            }
        }
    }

    private func title(for day: Date) -> String {
        let date = Self.format(day, "EEEE d MMM")
        if Calendar.current.isDateInToday(day) { return "Today · \(date)" }
        if Calendar.current.isDateInTomorrow(day) { return "Tomorrow · \(date)" }
        return date
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
