import SwiftUI
import AppKit
import Domain
import Infrastructure

/// All-providers overview dashboard ("ce qu'il me reste").
///
/// Comprehension-first layout: rows sorted by worst
/// remaining percentage (or soonest reset), one-click window selector
/// Session 5h / Semaine / Tout driving both the headline number and the
/// ordering, relative reset times only, one stylized row per LLM identity.
struct OverviewDashboardView: View {
    let providers: [any AIProvider]
    @Bindable var settings: AppSettings
    /// Removes a whole provider from Comux (account-scoped rows use the
    /// catalog's account removal instead). Never touches the tool's own config.
    var onRemoveProvider: ((String) -> Void)? = nil
    /// Whether this instance renders the shared `+` account catalogue. The
    /// catalogue holds ONE presentation flag on the shared model, so two live
    /// instances (the compact menu and the Dashboard window) rendered the same
    /// form twice. The menu is the account surface for now;
    /// the Dashboard's own Resources section takes over in a later batch.
    var rendersAccountCatalog: Bool = true
    /// False where the calendar is already on screen beside the list.
    var offersCalendar: Bool = true

    @Environment(\.appTheme) private var theme
    @Environment(AccountCatalogModel.self) private var catalogModel
    @State private var calendarSnapshot: ProviderSnapshot?
    @State private var showsWeek = false
    /// Bumped on every removal so the list rebuilds even when the underlying
    /// collection is unchanged (account-scoped rows mutate the provider's
    /// accounts, not the roster membership).
    @State private var removalRevision = 0

    private var rows: [ProviderSnapshot] {
        OverviewBuilder.sort(
            OverviewBuilder.build(providers: providers),
            by: settings.overviewSort,
            filter: settings.overviewWindowFilter
        )
    }

    /// Count of filtered windows under 10% remaining — the "act now" footer.
    /// Stale windows are excluded (a multi-day-old manual sync or an errored
    /// provider's phantom 0% is not a real low), matching the health glyph.
    private var criticalCount: Int {
        OverviewBuilder.build(providers: providers)
            .flatMap { $0.windows }
            .filter { settings.overviewWindowFilter.matches($0.scope) && $0.percentRemaining < 10 && !$0.isDollarBased && !$0.isStale }
            .count
    }

    var body: some View {
        // In-popover detail swap: a SwiftUI `.sheet` never renders from an
        // NSPopover-backed MenuBarExtra (the popover greys out with nothing on top), so
        // the list is swapped for the detail inside the same popover.
        Group {
            if let detail = calendarSnapshot {
                ResetsCalendarSheet(
                    snapshot: detail,
                    onClose: { calendarSnapshot = nil },
                    onAddAccountFromPasteboard: ProviderCatalog.apiKeyAccountIDs.contains(detail.providerId)
                        ? { addAccountFromPasteboard(providerId: detail.providerId, providerName: detail.providerName) }
                        : nil,
                    onRemove: {
                        let parts = detail.id.split(separator: "|")
                        let accountId = parts.count > 1 ? String(parts[1]) : nil
                        calendarSnapshot = nil
                        removalRevision &+= 1
                        if let accountId {
                            Task { await catalogModel.removeAccount(providerId: detail.providerId, accountId: accountId) }
                        } else {
                            onRemoveProvider?(detail.providerId)
                        }
                    },
                    onOpenConsole: consoleURL(for: detail.providerId) == nil
                        ? nil
                        : { openConsole(providerId: detail.providerId) }
                )
            } else if showsWeek {
                ResetCalendarView(
                    week: ResetCalendar.week(rows: rows, now: Date()),
                    onClose: { showsWeek = false }
                )
            } else {
                overviewList
            }
        }
    }

    /// The provider's real web console (billing / usage / login), surfaced from
    /// the detail sheet's "Open console" button — NOT from the footer's
    /// Dashboard button, which opens Comux's own window.
    private func consoleURL(for providerId: String) -> URL? {
        providers.first(where: { $0.id == providerId })?.dashboardURL
    }

    private func openConsole(providerId: String) {
        guard let url = consoleURL(for: providerId) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Back to the list with the account catalog open on this provider, then
    /// enrol the pasteboard key there so validation feedback stays visible.
    private func addAccountFromPasteboard(providerId: String, providerName: String) {
        calendarSnapshot = nil
        catalogModel.present(providerId: providerId)
        let fallback = "\(providerName) \(rows.filter { $0.providerId == providerId }.count + 1)"
        Task { await catalogModel.addAPIAccountsFromPasteboard(providerId: providerId, fallbackLabel: fallback) }
    }

    private var overviewList: some View {
        let advice = UseFirst.advice(for: rows, now: Date())
        return VStack(spacing: 8) {
            controls
            if rendersAccountCatalog, catalogModel.isPresented {
                AccountCatalogView(model: catalogModel) {
                    withAnimation(.easeOut(duration: 0.15)) { catalogModel.isPresented = false }
                }
            }
            // Tight 4pt gaps between the thin single-line rows (R8) — the
            // controls/footer keep the wider 8pt breathing room above/below.
            VStack(spacing: 4) {
                ForEach(OverviewBuilder.groups(rows)) { group in
                    if group.isMultiAccount {
                        groupHeader(group)
                        if let line = advice[group.providerId] {
                            UseFirstLine(advice: line)
                        }
                        if settings.overviewExpandedGroups.contains(group.providerId) {
                            ForEach(group.rows) { row in
                                accountRow(row, showsPreferred: false).padding(.leading, 12)
                            }
                        }
                    } else if let row = group.rows.first {
                        accountRow(row)
                    }
                }
            }
            if criticalCount > 0 {
                footer
            }
        }
        .onAppear {
            // Pick up any external (CLI) roster change immediately on open,
            // without waiting for a file-system event.
            for provider in providers {
                (provider as? AccountUsageProvider)?.reloadOnAppear()
            }
        }
        .id("overview-\(removalRevision)")
    }

    // MARK: - Rows

    /// One dashboard row. Member rows of a multi-account group pass
    /// `showsPreferred: false`: the provider's preferred-model logo appears once, on
    /// the group header.
    private func accountRow(_ row: ProviderSnapshot, showsPreferred: Bool = true) -> some View {
        ProviderSnapshotRow(
            snapshot: row, filter: settings.overviewWindowFilter,
            preferredModels: showsPreferred ? preferredBadges(forProvider: row.providerId, rowId: row.id) : [],
            onTogglePreferred: showsPreferred ? { togglePreferred($0, rowId: row.id) } : nil
        )
        .contentShape(Rectangle())
        .onTapGesture {
            AppLog.ui.info("Overview row tapped: \(row.providerName) windows=\(row.windows.count)")
            calendarSnapshot = row
        }
    }

    /// Provider-level preferred LLM (Settings → provider) wins; the legacy
    /// row-level multi-select is the fallback so existing choices keep
    /// rendering. A display preference only — never a routing guarantee
    ///.
    private func preferredBadges(forProvider providerId: String, rowId: String) -> [ModelFamily] {
        if let raw = settings.providerPreferredModel[providerId],
           let family = ModelFamily(rawValue: raw) {
            return [family]
        }
        return ModelFamily.families(from: settings.preferredModels[rowId] ?? [])
    }

    /// Collapsed-by-default header of a multi-account provider: the most usable
    /// account's bars + "k/N dispo". Tap toggles; the members keep every action.
    private func groupHeader(_ group: ProviderGroup) -> some View {
        let expanded = settings.overviewExpandedGroups.contains(group.providerId)
        let summary = "\(group.usableCount)/\(group.rows.count) available"
        // The reconnect count is the actionable half of the summary: it renders
        // in the accent colour so a collapsed group advertises that tapping it
        // reveals the guided reconnect — not just a number.
        let reconnectSuffix = group.reconnectCount > 0 ? " · \(group.reconnectCount) to reconnect" : nil
        let ids = [group.providerId] + group.rows.map(\.id)
        let union = ids.flatMap { settings.preferredModels[$0] ?? [] }
        let badges: [ModelFamily]
        if let raw = settings.providerPreferredModel[group.providerId],
           let family = ModelFamily(rawValue: raw) {
            badges = [family]
        } else {
            badges = ModelFamily.families(from: union)
        }
        return ProviderSnapshotRow(
            snapshot: group.representative, filter: settings.overviewWindowFilter,
            disclosure: expanded, groupSummary: summary,
            groupSummaryAccent: reconnectSuffix,
            groupCount: group.rows.count,
            preferredModels: badges,
            onTogglePreferred: { togglePreferred($0, rowId: group.providerId) }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.15)) {
                if expanded { settings.overviewExpandedGroups.remove(group.providerId) }
                else { settings.overviewExpandedGroups.insert(group.providerId) }
            }
        }
    }

    private func togglePreferred(_ family: ModelFamily, rowId: String) {
        settings.preferredModels[rowId] = PreferredModelsToggle.toggled(
            family, in: settings.preferredModels[rowId]
        )
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 8) {
            // One-click window selector (R11) — drives display AND sort key.
            Picker("Window", selection: Binding(
                get: { settings.overviewWindowFilter },
                set: { settings.overviewWindowFilter = $0 }
            )) {
                ForEach(OverviewWindowFilter.allCases) { filter in
                    Text(filter.displayName).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // Sort mode: % restant (default) / Reset le plus proche.
            Menu {
                ForEach(OverviewSort.allCases) { sort in
                    Button {
                        settings.overviewSort = sort
                    } label: {
                        if settings.overviewSort == sort {
                            Label(sort.displayName, systemImage: "checkmark")
                        } else {
                            Text(sort.displayName)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(theme.glassBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(theme.glassBorder, lineWidth: 1)
                    )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if offersCalendar {
                Button {
                    showsWeek = true
                } label: {
                    Image(systemName: "calendar")
                        .font(theme.font(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accentPrimary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.glassBackground))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.glassBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Resets of every account over the next 7 days")
                .accessibilityLabel("Reset calendar")
            }

            if rendersAccountCatalog {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { catalogModel.isPresented.toggle() }
                } label: {
                    Image(systemName: catalogModel.isPresented ? "minus" : "plus")
                        .font(theme.font(size: 10, weight: .bold))
                        .foregroundStyle(theme.accentPrimary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.glassBackground))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.glassBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Add an account (verified catalog) or enable a connection")

                // Global paste: shapes route themselves (oc_… → OpenCode Go,
                // Ollama form → Ollama). Never forces a provider choice up front.
                Button {
                    Task { await catalogModel.addAPIAccountsFromPasteboard(
                        providerId: "opencode-go", fallbackLabel: "Account", autoRoute: true) }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(theme.font(size: 10, weight: .semibold))
                        .foregroundStyle(theme.accentPrimary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.glassBackground))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.glassBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Paste API keys: each key joins its provider (OpenCode Go, Ollama)")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill")
                .font(theme.font(size: 10))
                .foregroundStyle(theme.statusColor(for: .critical))
            Text("\(criticalCount) window\(criticalCount > 1 ? "s" : "") under 10%")
                .font(theme.font(size: 11, weight: .medium))
                .foregroundStyle(theme.textSecondary)
            Spacer()
        }
        .padding(.vertical, 2)
    }
}
