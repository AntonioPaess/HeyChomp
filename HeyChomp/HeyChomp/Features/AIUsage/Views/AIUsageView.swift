import SwiftUI
import Charts

private enum UsagePeriod: String, CaseIterable { case today = "Today", week = "This week", month = "This month"
    var start: Date {
        Calendar.current.dateInterval(of: self == .today ? .day : self == .week ? .weekOfYear : .month, for: .now)?.start ?? .now
    }
}

/// Guarda as contas da tela até os dados ou o período mudarem. Sem isto, cada quadro
/// percorria todos os registros dezenas de vezes no fio principal e o Mac travava.
@MainActor final class UsageMemo {
    private var values: [String: (key: AnyHashable, value: Any)] = [:]
    func value<T>(_ name: String, _ key: AnyHashable, _ make: () -> T) -> T {
        if let saved = values[name], saved.key == key, let value = saved.value as? T { return value }
        let value = make()
        values[name] = (key, value)
        return value
    }
}

/// Totais do período para "Uso de IA", em uma só passada pelos registros.
struct UsagePeriodSummary {
    var total: Int64 = 0
    var byProvider: [(AIProvider, Int64)] = []
    var byDay: [(Date, Int64)] = []
    var costUSD: Double?
    var costByDay: [Double] = []

    /// Os que mais gastaram no período: nome e tokens, do maior para o menor.
    static func ranking(_ points: [AIUsagePoint], since: Date, limit: Int = 4, name: (AIUsagePoint) -> String) -> [(String, Int64)] {
        var totals: [String: Int64] = [:]
        for point in points where point.date >= since { totals[name(point), default: 0] += point.total }
        return Array(totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(limit)).map { ($0.key, $0.value) }
    }
    static func byHour(_ points: [AIUsagePoint], today: Date, calendar: Calendar = .current) -> [(Date, Int64)] {
        var totals = [Int64](repeating: 0, count: 24)
        for point in points where calendar.isDate(point.date, inSameDayAs: today) { totals[calendar.component(.hour, from: point.date)] += point.total }
        return totals.enumerated().map { (calendar.date(bySettingHour: $0.offset, minute: 0, second: 0, of: today) ?? today, $0.element) }
    }

    init() {}
    init(points all: [AIUsagePoint], days: Int, today: Date, calendar: Calendar = .current, estimate: ([AIUsagePoint], AIProvider) -> TokenEstimate) {
        let starts = (0..<max(days, 1)).map { calendar.date(byAdding: .day, value: $0 - max(days, 1) + 1, to: today) ?? today }
        var perDay = [Int64](repeating: 0, count: starts.count), groups: [AIProvider: [AIUsagePoint]] = [:]
        var dayGroups = [[AIProvider: [AIUsagePoint]]](repeating: [:], count: starts.count)
        for point in all where point.date >= starts[0] {
            total += point.total
            groups[point.provider, default: []].append(point)
            if let day = starts.lastIndex(where: { $0 <= point.date }) { perDay[day] += point.total; dayGroups[day][point.provider, default: []].append(point) }
        }
        byDay = Array(zip(starts, perDay))
        byProvider = AIProvider.allCases.map { ($0, groups[$0]?.reduce(0) { $0 + $1.total } ?? 0) }
        costByDay = dayGroups.map { day in day.reduce(0) { $0 + NSDecimalNumber(decimal: estimate($1.value, $1.key).usd).doubleValue } }
        let estimates = groups.map { estimate($0.value, $0.key) }
        if estimates.contains(where: \.hasValue) { costUSD = estimates.reduce(0) { $0 + NSDecimalNumber(decimal: $1.usd).doubleValue } }
    }
}

struct AIUsageView: View {
    @EnvironmentObject private var codex: CodexUsageViewModel
    @EnvironmentObject private var usage: AIUsageViewModel
    @EnvironmentObject private var preferences: CompanionPreferences
    @Environment(\.islandGlass) private var glass
    @Environment(\.workspaceGlass) private var workspace
    @Environment(\.islandPreview) private var preview
    @State private var provider: AIProvider = .codex
    @State private var period: UsagePeriod = .today
    @State private var details = false
    @State private var selectedHour: Int?
    @State private var selectedDay: Date?
    @State private var memo = UsageMemo()
    private var providers: [AIProvider] { usage.usedProviders(codex: codex) }
    /// Chave das contas guardadas: dados, provedor, período e o dia de hoje.
    private var key: String { "\(usage.dataRevision)|\(provider.rawValue)|\(period.rawValue)|\(Calendar.current.startOfDay(for: .now).timeIntervalSince1970)" }
    var showsHeader = true
    var onOpenRoom: (() -> Void)?
    init(initialHour: Int? = nil, showsHeader: Bool = true, onOpenRoom: (() -> Void)? = nil) { self.showsHeader = showsHeader; self.onOpenRoom = onOpenRoom; _selectedHour = State(initialValue: initialHour) }
    private var points: [AIUsagePoint] { memo.value("points", key) { usage.analytics.filtered(provider: provider, since: period.start) } }
    private var dense: Bool { glass && !workspace }
    private var summaryHeight: CGFloat { dense ? 96 : 150 }
    private var rankingHeight: CGFloat { dense ? 96 : 162 }
    private var heading: Font { dense ? .system(size: 10.5, weight: .semibold) : .headline }
    private var detail: Font { dense ? .system(size: 9) : .caption }
    private var cardPadding: CGFloat? { dense ? 10 : nil }
    var body: some View {
        VStack(alignment: .leading, spacing: dense ? 10 : 16) {
            if showsHeader || providers.count > 1 { HStack {
                if showsHeader { Text("AI agents").font(.title2.weight(.semibold)) }
                Spacer()
                if providers.count > 1 {
                    ForEach(providers) { choice in
                        Button(choice.title) { provider = choice }.buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(provider == choice ? CompanionStyle.accentInk : CompanionStyle.muted)
                    }
                }
                HStack(spacing: 3) {
                    ForEach(UsagePeriod.allCases, id: \.self) { choice in
                        Button(choice == .today ? "Today" : choice == .week ? "Week" : "Month") { period = choice }
                            .buttonStyle(.plain).font(.caption.weight(.semibold)).padding(.horizontal, 11).frame(height: 26)
                            .foregroundStyle(period == choice ? CompanionStyle.accentInk : CompanionStyle.muted)
                            .background(period == choice ? CompanionStyle.accent.opacity(0.14) : .clear, in: SoftRect())
                            .accessibilityValue(period == choice ? "Selected" : "")
                    }
                }
            } }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: dense ? 10 : 16) { limits.frame(minWidth: 280, maxWidth: .infinity); spending.frame(minWidth: 280, maxWidth: .infinity) }
                VStack(spacing: 16) { limits; spending }
            }
            currentWork
            if points.isEmpty && !preview {
                // Nothing recorded yet: Ada says so once, instead of a page of empty charts.
                OwnerSays(persona: .ada, text: "Nothing recorded in this period. When you use Codex, Claude Code or Antigravity on this Mac, the hours, models and projects show up here.", compact: dense)
                    .padding(.vertical, dense ? 2 : 8)
            } else {
                trend
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: dense ? 10 : 16) { ranking("Models", symbol: "cpu", key: \.model).frame(minWidth: 240, maxWidth: .infinity); ranking("Projects", symbol: "folder", key: \.project).frame(minWidth: 240, maxWidth: .infinity) }
                    VStack(spacing: 16) { ranking("Models", symbol: "cpu", key: \.model); ranking("Projects", symbol: "folder", key: \.project) }
                }
            }
            // The 13-week grid only earns its space when there is history to show.
            if preview || !daily.isEmpty { activity }
            HStack {
                Text("Hourly, model and project charts · Partial local history").font(.caption2)
                Spacer()
                if let updated = usage.activityUpdatedAt { Text("Updated \(updated.formatted(date: .omitted, time: .shortened))").font(.caption2) }
                Button { Task { await usage.refreshNow(codex: codex) } } label: { Image(systemName: "arrow.clockwise").font(.caption2) }
                    .buttonStyle(.plain).disabled(usage.isReadingAll).help("Refresh now").accessibilityLabel("Refresh now")
            }.foregroundStyle(CompanionStyle.muted)
            Button("Tokens, charges & connections") { details = true }.buttonStyle(.plain).font(.caption).foregroundStyle(CompanionStyle.accentInk)
        }
        .foregroundStyle(CompanionStyle.ink)
        .sheet(isPresented: $details) {
            VStack(spacing: 16) {
                HStack { Text("AI data & connections").font(.title3.weight(.semibold)); Spacer(); Button("Done") { details = false }.buttonStyle(CompanionButtonStyle()) }
                ScrollView { AIUsageDetailsView() }.scrollIndicators(.hidden)
            }.padding(28).frame(width: 720, height: 580).background { WorkspaceBackdrop() }.preferredColorScheme(preferences.appearance.colorScheme).environment(\.surfaceGlassEnabled, preferences.windowGlass).environment(\.workspaceGlass, true)
        }
        .onAppear {
            if let first = providers.first { provider = first }
            if usage.antigravityEnabled && usage.effectiveAntigravityReport == nil {
                Task { await usage.refresh(codexEnabled: codex.enabled) }
            }
        }
        .onChange(of: providers) { _, choices in
            if !choices.contains(provider), let first = choices.first { provider = first }
            selectedHour = nil; selectedDay = nil
        }
        .onChange(of: provider) { _, next in
            selectedHour = nil; selectedDay = nil
            if next == .antigravity && usage.effectiveAntigravityReport == nil {
                Task { await usage.refresh(codexEnabled: codex.enabled) }
            }
        }
    }

    @ViewBuilder private var limits: some View {
        if provider == .codex { CodexUsageView(compact: true, dashboard: true, cardHeight: summaryHeight) }
        else { localLimitsCard }
    }

    private var localLimitsCard: some View {
        let report = provider == .claude ? usage.effectiveClaudeReport : usage.effectiveAntigravityReport
        let title = provider == .claude ? "Claude" : "Antigravity"
        return VStack(alignment: .leading, spacing: dense ? 5 : 10) {
            HStack {
                ProviderMark(provider: provider, size: dense ? 18 : 28)
                Text(LocalizedStringKey(title)).font(heading)
                if let plan = report?.planType { Text(plan).font(.caption2.weight(.semibold)).foregroundStyle(CompanionStyle.accentInk) }
                Spacer()
                Button { Task { await usage.refresh(codexEnabled: codex.enabled) } } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(.plain).focusEffectDisabled().disabled(usage.isRefreshing).accessibilityLabel("Refresh \(title) limits")
            }
            if let report {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: dense ? 6 : 10) {
                        if provider == .antigravity {
                            if report.isCurrentAntigravity(at: context.date), let window = report.primary { AntigravityAllowanceView(window: window, now: context.date) }
                            else { Text("Current limits unavailable").font(.caption) }
                        } else {
                            if let window = report.primary { QuotaWindowView(window: window.window, now: context.date, compact: true, dense: dense) }
                            if let window = report.secondary { QuotaWindowView(window: window.window, now: context.date, compact: true, dense: dense) }
                        }
                    }
                }
                if !dense && provider == .claude { Text(usage.claudeSource).font(.caption2).foregroundStyle(CompanionStyle.muted) }
            } else {
                if usage.isRefreshing { SkeletonLines(lines: 2, height: dense ? 6 : 8) }
                else { Text("Subscription limits unavailable").font(.callout).foregroundStyle(CompanionStyle.muted) }
            }
        }.companionCard(height: summaryHeight, padding: cardPadding)
    }

    private var spending: some View {
        let points = points
        let (input, output, cache) = memo.value("sums", key) { points.reduce(into: (Int64(0), Int64(0), Int64(0))) { $0.0 += $1.input; $0.1 += $1.output; $0.2 += $1.cached } }
        let estimate = memo.value("estimate", key) { usage.estimate(points, provider: provider) }
        return VStack(alignment: .leading, spacing: dense ? 3 : 8) {
            HStack {
                Label("Spending", systemImage: "dollarsign.circle").font(heading); Spacer()
                if dense && !showsHeader && !preview {
                    Menu { ForEach(UsagePeriod.allCases, id: \.self) { choice in Button(LocalizedStringKey(choice.rawValue)) { period = choice } } }
                    label: { Text(LocalizedStringKey(period.rawValue)).font(detail) }.menuStyle(.borderlessButton).fixedSize()
                } else { Text(LocalizedStringKey(period.rawValue)).font(detail).foregroundStyle(CompanionStyle.muted) }
            }
            if estimate.hasValue {
                Text(estimate.label).font(.system(size: dense ? 27 : 32, weight: .medium)).monospacedDigit()
            } else {
                Text("Estimate unavailable").font(dense ? .system(size: 12, weight: .medium) : .title3.weight(.medium))
                Button("Prices & sources") { details = true }.buttonStyle(.plain).foregroundStyle(CompanionStyle.accentInk).font(detail)
            }
            Capsule().fill(CompanionStyle.accent).frame(height: dense ? 3 : 4)
            (points.isEmpty ? Text("No token records for this period") : Text("\(short(input + output)) tokens · \(input > 0 ? Int(Double(cache) / Double(input) * 100) : 0)% \(tr("da entrada em cache", "input cache"))"))
                .font(detail).foregroundStyle(CompanionStyle.muted)
            HStack(spacing: 6) {
                Text("API equivalent").font(dense ? .system(size: 8) : .caption2).foregroundStyle(CompanionStyle.muted)
                if estimate.unpricedTokens > 0 { Text("\(short(estimate.unpricedTokens)) unpriced").font(dense ? .system(size: 8) : .caption2).foregroundStyle(CompanionStyle.muted) }
            }.help("API token value, not your subscription bill. " + usage.pricingDescription(provider) + " · Input \(input.formatted()) · Output \(output.formatted()) · Cache \(cache.formatted()) · Unpriced \(estimate.unpricedTokens.formatted()) tokens")
        }.companionCard(height: summaryHeight, padding: cardPadding)
    }
    private func metric(_ label: String, _ value: Int64) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(label).font(.caption2).foregroundStyle(CompanionStyle.muted); Text(points.isEmpty ? "—" : value.formatted()).font(.callout.weight(.medium)) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var currentWork: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let work = usage.analytics.work.filter { $0.provider == provider && $0.isCurrent(at: context.date) }
            VStack(alignment: .leading, spacing: dense ? 8 : 12) {
                HStack(spacing: 8) {
                    Label("Now", systemImage: "waveform.path.ecg").font(heading)
                    Circle().fill(work.isEmpty ? CompanionStyle.muted : CompanionStyle.accent).frame(width: 7, height: 7)
                    Spacer()
                    // Opening Ada's conversations lives with her live work, not as a lone button row.
                    if let onOpenRoom { Button(action: onOpenRoom) { Label("Open Ada’s room", systemImage: "bubble.left.and.bubble.right") }.buttonStyle(CompanionButtonStyle(compact: true)) }
                }
                if work.isEmpty {
                    HStack(spacing: 14) {
                        CompanionCharacter(size: dense ? 24 : 36, avatar: .ada, animates: preferences.characterMotion && !preferences.usesReducedMotion, voicePhase: usage.hasPendingRead ? .thinking : .inactive)
                        VStack(alignment: .leading, spacing: 4) { Text(usage.hasPendingRead ? "Updating activity…" : "Ready when you are.").font(heading); Text("Active AI work appears here automatically after monitoring is enabled.").font(detail).foregroundStyle(CompanionStyle.muted) }
                    }
                } else {
                    ForEach(work.prefix(2)) { task in
                        HStack(spacing: 14) {
                            CompanionCharacter(size: dense ? 22 : 36, avatar: .ada, animates: preferences.characterMotion && !preferences.usesReducedMotion, focusing: true, voicePhase: .working)
                            VStack(alignment: .leading, spacing: dense ? 2 : 5) {
                                HStack { ProviderMark(provider: task.provider, size: dense ? 14 : 22); Text(task.project).font(heading).lineLimit(1) }
                                Text("\(modelName(task.model)) · \(task.output.formatted()) recent output").font(detail).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                            }
                            Spacer()
                            Text(task.elapsed(at: context.date)).font(dense ? .system(size: 13, weight: .semibold) : .title3.weight(.semibold)).monospacedDigit().foregroundStyle(CompanionStyle.accentInk)
                        }
                    }
                }
            }.companionCard(padding: cardPadding)
        }
    }
    private var trend: some View {
        let byHour = memo.value("hours", key) {
            Dictionary(grouping: usage.analytics.filtered(provider: provider, since: Calendar.current.startOfDay(for: .now))) { Calendar.current.component(.hour, from: $0.date) }
        }
        let hours = memo.value("hourTotals", key) { (0..<24).map { hour in byHour[hour]?.reduce(Int64(0)) { $0 + $1.total } ?? 0 } }
        let peak = max(1, hours.max() ?? 0)
        return VStack(alignment: .leading, spacing: dense ? 5 : 16) {
            HStack { Label("Trend", systemImage: "chart.bar.xaxis").font(heading); Spacer(); (byHour.isEmpty ? Text("Today · No records") : Text(verbatim: "\(tr("Hoje", "Today")) · \(short(hours.reduce(0, +))) tokens")).font(detail).foregroundStyle(CompanionStyle.muted) }
            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<24, id: \.self) { hour in
                        let value = hours[hour]
                        RoundedRectangle(cornerRadius: 4)
                            .fill(value > 0 ? CompanionStyle.accent : CompanionStyle.separator)
                            .frame(maxWidth: .infinity)
                            .frame(height: value > 0 ? max(3, geometry.size.height * Double(value) / Double(peak)) : 3)
                            .frame(height: geometry.size.height, alignment: .bottom)
                            .contentShape(Rectangle())
                            .onHover { inside in selectedHour = inside ? hour : (selectedHour == hour ? nil : selectedHour) }
                            .onTapGesture { selectedHour = hour }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { selectedHour = hour }
                            .accessibilityLabel(String(format: "%02d:00, %@ tokens", hour, value.formatted()))
                    }
                }.frame(height: geometry.size.height, alignment: .bottom)
            }.frame(height: dense ? 58 : 108)
                .accessibilityLabel("Today's hourly token usage")
            HStack { Text("00"); Spacer(); Text("12"); Spacer(); Text("23") }.font(.caption2).foregroundStyle(CompanionStyle.muted)
            let selection = selectedHour.flatMap { byHour[$0] } ?? []
            VStack(alignment: .leading, spacing: dense ? 2 : 5) {
                Text(selectedHour.map { String(format: "%02d:00–%02d:00 · %@ tokens", $0, $0 + 1, hours[$0].formatted()) } ?? NSLocalizedString("Hover or select an hour to see its tokens and value.", comment: "")).font(dense ? .system(size: 9, weight: .semibold) : .caption.weight(.semibold))
                Text(selectedHour == nil ? NSLocalizedString("Input · Output · Cache read · API equivalent", comment: "") : tr("Entrada \(selection.reduce(0) { $0 + $1.input }.formatted()) · Saída \(selection.reduce(0) { $0 + $1.output }.formatted()) · Cache \(selection.reduce(0) { $0 + $1.cached }.formatted()) · \(selection.isEmpty ? "$0.00" : usage.estimate(selection, provider: provider).label)", "Input \(selection.reduce(0) { $0 + $1.input }.formatted()) · Output \(selection.reduce(0) { $0 + $1.output }.formatted()) · Cache \(selection.reduce(0) { $0 + $1.cached }.formatted()) · \(selection.isEmpty ? "$0.00" : usage.estimate(selection, provider: provider).label)"))
                    .font(dense ? .system(size: 8) : .caption2).foregroundStyle(CompanionStyle.muted)
            }.frame(height: dense ? 25 : 42, alignment: .topLeading).accessibilityElement(children: .combine)
        }.companionCard(height: dense ? 144 : nil, padding: cardPadding)
    }
    private func ranking(_ title: String, symbol: String, key: KeyPath<AIUsagePoint, String>) -> some View {
        let isModels = title == "Models"
        let points = points
        let groups: [(String, Int64)] = memo.value("ranking " + title, self.key) {
            var totals: [String: Int64] = [:]
            for point in points { totals[point[keyPath: key], default: 0] += point.total }
            if isModels { totals = totals.reduce(into: [:]) { $0[modelName($1.key), default: 0] += $1.value } }
            return totals.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
        }
        let unknownModel = isModels && memo.value("unknown", self.key) { points.contains { $0.model == "Unknown model" } }
        return VStack(alignment: .leading, spacing: dense ? 6 : 12) {
            Label(LocalizedStringKey(title), systemImage: symbol).font(heading)
            if groups.isEmpty { OwnerSays(persona: .ada, text: "No records for this period", compact: dense) }
            ForEach(Array(groups.prefix(3).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 8) {
                    Text(item.0).font(dense ? .system(size: 10.5, weight: .medium) : .callout.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    GeometryReader { geometry in Capsule().fill(title == "Models" ? CompanionStyle.accent : CompanionStyle.ink).frame(width: max(3, geometry.size.width * Double(item.1) / Double(max(1, groups.first?.1 ?? 1)))) }.frame(width: 64, height: 4)
                    Text(short(item.1)).font(detail).monospacedDigit().foregroundStyle(CompanionStyle.muted).fixedSize()
                }.accessibilityElement(children: .combine)
                .help("\(item.0): \(item.1.formatted()) tokens · \(period.rawValue)")
            }
        }.companionCard(height: rankingHeight, padding: cardPadding)
            .help(unknownModel ? "Model not recorded: the source has no model metadata. These tokens remain in totals." : "\(title) · \(period.rawValue)")
    }
    private var daily: [Date: Int64] {
        memo.value("daily", "\(key)|\(codex.enabled)|\(usage.accountUpdatedAt?.timeIntervalSince1970 ?? 0)|\(usage.accountActivity == nil)") { readDaily() }
    }
    private func readDaily() -> [Date: Int64] {
        let calendar = Calendar.current
        if provider == .codex, let buckets = codex.enabled ? usage.accountActivity?.dailyUsageBuckets : nil {
            return buckets.reduce(into: [:]) { result, day in
                let parts = day.startDate.split(separator: "-").compactMap { Int($0) }
                if parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])), day.tokens >= 0 { result[date] = day.tokens }
            }
        }
        return Dictionary(grouping: usage.analytics.points.filter { $0.provider == provider }, by: { calendar.startOfDay(for: $0.date) }).mapValues { $0.reduce(0) { $0 + $1.total } }
    }
    private var activity: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        let dates = (0..<91).map { calendar.date(byAdding: .day, value: $0 - 90, to: today)! }
        let values = daily, peak = dates.map { values[$0] ?? 0 }.max() ?? 0
        let total = dates.reduce(Int64(0)) { $0 + (values[$1] ?? 0) }
        let active = dates.filter { (values[$0] ?? 0) > 0 }.count
        let source = provider == .codex && usage.accountActivity?.dailyUsageBuckets != nil ? "Codex account activity" : "Partial local history"
        let accountStreak: Int64? = provider == .codex ? usage.accountActivity?.summary?.currentStreakDays : nil
        let streak = accountStreak ?? localStreak(values, today: today, calendar: calendar)
        return VStack(alignment: .leading, spacing: dense ? 5 : 16) {
            HStack { Label("Activity", systemImage: "square.grid.3x3.fill").font(heading); Spacer(); if streak > 0 { Label("\(streak)", systemImage: "flame.fill").font(detail.weight(.medium)).foregroundStyle(.orange) } }
            HStack(alignment: .top, spacing: 22) {
                HStack(spacing: dense ? 3 : 4) {
                    ForEach(0..<13) { week in
                        VStack(spacing: dense ? 3 : 4) {
                            ForEach(0..<7) { day in
                                let date = dates[week * 7 + day], count = values[date] ?? 0
                                RoundedRectangle(cornerRadius: 3).fill(count == 0 ? CompanionStyle.separator.opacity(0.5) : CompanionStyle.edge.opacity(0.25 + 0.75 * Double(count) / Double(max(1, peak))))
                                    .frame(width: dense ? 7 : 12, height: dense ? 7 : 12)
                                    .contentShape(Rectangle())
                                    .onHover { inside in selectedDay = inside ? date : (selectedDay == date ? nil : selectedDay) }
                                    .onTapGesture { selectedDay = date }
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityAction { selectedDay = date }
                                    .help("\(date.formatted(date: .abbreviated, time: .omitted)): \(values[date].map { "\($0.formatted()) tokens" } ?? "No record")")
                                    .accessibilityLabel("\(date.formatted(date: .abbreviated, time: .omitted)), \(values[date].map { "\($0.formatted()) tokens" } ?? "No record")")
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: dense ? 2 : 6) { Text(values.isEmpty ? "—" : short(total)).font(dense ? .system(size: 22, weight: .semibold) : .title.weight(.semibold)); Text("13 weeks").font(detail).foregroundStyle(CompanionStyle.muted); Spacer(minLength: dense ? 4 : 8); Text(values.isEmpty ? "Activity unavailable" : "\(active) active days").font(detail); Text(source).font(dense ? .system(size: 8) : .caption2).foregroundStyle(CompanionStyle.muted) }
                Spacer(minLength: 0)
            }
            Text(selectedDay.map { date in "\(date.formatted(date: .abbreviated, time: .omitted)) · \(values[date].map { "\($0.formatted()) tokens" } ?? "No record")" } ?? "Hover or select a day for its exact usage.")
                .font(detail).foregroundStyle(CompanionStyle.muted).frame(height: dense ? 12 : 18, alignment: .leading)
            if !dense, provider == .codex, let updated = usage.accountUpdatedAt {
                Text("\(usage.accountRefreshFailed ? tr("Última leitura da conta", "Last account reading") : tr("Conta atualizada", "Account updated")) \(updated.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(usage.accountRefreshFailed ? .orange : CompanionStyle.muted)
            } else if !dense, provider != .codex, let updated = usage.activityUpdatedAt ?? usage.updatedAt {
                Text("Activity updated \(updated.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(CompanionStyle.muted)
            }
            if let date = dates.max(by: { (values[$0] ?? 0) < (values[$1] ?? 0) }), peak > 0 {
                HStack { Text("Most intense day"); Spacer(); Text("\(date.formatted(date: .abbreviated, time: .omitted)) · \(short(peak))") }.font(detail).foregroundStyle(CompanionStyle.muted)
            }
        }.companionCard(height: dense ? 144 : nil, padding: cardPadding)
    }
    private func localStreak(_ values: [Date: Int64], today: Date, calendar: Calendar) -> Int64 {
        var count: Int64 = 0
        var cursor = today
        if (values[cursor] ?? 0) == 0, let yesterday = calendar.date(byAdding: .day, value: -1, to: today), (values[yesterday] ?? 0) > 0 {
            cursor = yesterday
        }
        while (values[cursor] ?? 0) > 0 {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }
    private func modelName(_ model: String) -> String { Self.modelTitle(model) }
    static func modelTitle(_ model: String) -> String {
        if model == "Unknown model" || model == "gemini-antigravity" { return "Model not recorded" }
        if model.hasPrefix("gemini-4-argon") { return "Gemini 4 Argon" }
        if model.hasPrefix("gemini-3.8-flash") || model.hasPrefix("gemini-3-8-flash") { return "Gemini 3.8 Flash" }
        if model.hasPrefix("claude-opus-5-5") || model.hasPrefix("claude-opus-5.5") { return "Claude Opus 5.5" }
        if model.hasPrefix("claude-sonnet-5-5") || model.hasPrefix("claude-sonnet-5.5") { return "Claude Sonnet 5.5" }
        if model.hasPrefix("gpt-oss-120b") { return "GPT-OSS 120B" }
        if model.hasPrefix("gpt-") { return "GPT-" + model.dropFirst(4).split(separator: "-").enumerated().map { $0.offset == 0 ? String($0.element) : $0.element.capitalized }.joined(separator: " ") }
        if model.hasPrefix("gemini-") { return "Gemini " + model.dropFirst(7).split(separator: "-").map(\.capitalized).joined(separator: " ") }
        return model
    }
    private func short(_ value: Int64) -> String { value.formatted(.number.notation(.compactName)) }
}

struct AntigravityAllowanceView: View {
    var window: ClaudeLimitsReport.ReportWindow
    var now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(window.scope ?? "Model allowance").font(.caption.weight(.semibold))
            Text(verbatim: "\(Int(window.usedPercent.rounded()))% \(tr("usado", "used"))").font(.caption).monospacedDigit()
            ProgressView(value: window.usedPercent, total: 100).accessibilityLabel("Allowance used")
            if let reset = window.resetsAt {
                Text(tr("Renova em ", "Resets ") + Date(timeIntervalSince1970: reset).formatted(date: .abbreviated, time: .shortened)).font(.caption2)
            } else { Text("Reset time unavailable").font(.caption2) }
            if window.durationKnown != true { Text("Window duration not supplied by local server").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Uso de IA (01/12, reference "Pinea": numbers, Species Mix ring, Holiday Orders bars)

/// Uso de IA as a dashboard: three numbers, a ring by provider, daily bars with today's
/// balloon and the two Codex limits as arcs. Empty data keeps the same structure with "—".
/// The full detail (models, projects, prices, connections) opens from "↗".
struct AIUsageOverview: View {
    let en: Bool
    var onOpenRoom: (() -> Void)?
    @EnvironmentObject private var codex: CodexUsageViewModel
    @EnvironmentObject private var usage: AIUsageViewModel
    @Environment(\.islandPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var days: Int
    @State private var provider: AIProvider?
    @State private var details = false
    @State private var grown = false
    @State private var hovered: Date?
    @State private var memo = UsageMemo()
    @Environment(\.pageFit) private var fit
    init(en: Bool, days: Int = 7, provider: AIProvider? = nil, onOpenRoom: (() -> Void)? = nil) {
        self.en = en; self.onOpenRoom = onOpenRoom
        _days = State(initialValue: days); _provider = State(initialValue: provider)
    }
    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var since: Date { Calendar.current.date(byAdding: .day, value: -(days - 1), to: today) ?? .now }
    private var key: String { "\(usage.dataRevision)|\(days)|\(provider?.rawValue ?? "")|\(today.timeIntervalSince1970)" }
    private var points: [AIUsagePoint] {
        memo.value("points", key) { provider.map { chosen in usage.analytics.points.filter { $0.provider == chosen } } ?? usage.analytics.points }
    }
    /// O período inteiro, com as três IAs: base do anel, que serve também de filtro.
    private var everyone: UsagePeriodSummary {
        memo.value("everyone", key) { UsagePeriodSummary(points: usage.analytics.points, days: days, today: today) { usage.estimate($0, provider: $1) } }
    }
    /// O que o filtro deixou passar: números, barras e listas.
    private var summary: UsagePeriodSummary {
        provider == nil ? everyone : memo.value("summary", key) { UsagePeriodSummary(points: points, days: days, today: today) { usage.estimate($0, provider: $1) } }
    }
    private var bars: [(Date, Int64)] { days > 1 ? summary.byDay : memo.value("hours", key) { UsagePeriodSummary.byHour(points, today: today) } }
    private var models: [(String, Int64)] { memo.value("models", key) { UsagePeriodSummary.ranking(points, since: since) { AIUsageView.modelTitle($0.model) } } }
    private var projects: [(String, Int64)] { memo.value("projects", key) { UsagePeriodSummary.ranking(points, since: since) { $0.project } } }
    private var total: Int64 { summary.total }
    /// First read still running and nothing saved yet: show the structure in grey.
    private var loading: Bool { usage.hasPendingRead && usage.analytics.points.isEmpty }
    private var working: [AIWork] { usage.analytics.work.filter { $0.isCurrent(at: .now) && (provider == nil || $0.provider == provider) } }

    var body: some View {
        Group { if fit.widget { widget } else { page } }
        .foregroundStyle(CompanionStyle.ink)
        .onAppear { if preview || reduceMotion { grown = true } else { withAnimation(.spring(duration: 0.8, bounce: 0.15).delay(0.2)) { grown = true } } }
        .sheet(isPresented: $details) {
            VStack(spacing: 12) {
                HStack { Spacer(); Button(en ? "Done" : "Concluído") { details = false }.buttonStyle(CompanionButtonStyle()) }
                ScrollView { AIUsageView(showsHeader: false, onOpenRoom: onOpenRoom) }
            }.padding(20).frame(width: 820, height: 640).background(CompanionStyle.background)
        }
    }

    /// No widget, os mesmos cartões na largura do lugar: primeiro o limite, que é o que se vai conferir.
    private var widget: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) { filters; Spacer(minLength: 0); buttons }
            PageRow { limits; if !fit.column { providerRing } }
            HStack(spacing: 10) { tokensTile; costTile }.frame(height: 150)
            usageBars.frame(height: 216)
            if fit.column { providerRing.frame(height: 190) }
            Button { onOpenRoom?() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "terminal").foregroundStyle(CompanionStyle.muted)
                    Text(verbatim: working.isEmpty ? (en ? "No agent running" : "Nenhum agente rodando") : working.prefix(2).map { "\($0.provider.title) · \($0.project)" }.joined(separator: ", ")).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(en ? "Conversations" : "Conversas").foregroundStyle(CompanionStyle.muted); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(CompanionStyle.muted)
                }.font(.system(size: 13)).padding(.horizontal, 16).frame(height: 46).dashCard(radius: 18).contentShape(Rectangle())
            }.buttonStyle(PressScale())
            PageRow { ranking(en ? "Models" : "Modelos", models); ranking(en ? "Projects" : "Projetos", projects) }
        }
    }
    @ViewBuilder private var filters: some View {
        filter(provider?.title ?? (en ? "All AIs" : "Todas as IAs"), hint: en ? "Filter by provider" : "Filtrar por provedor") {
            Button(en ? "All AIs" : "Todas as IAs") { choose(nil) }
            Divider()
            ForEach(AIProvider.allCases) { item in Button(item.title) { choose(item) } }
        }
        filter(label(days), hint: en ? "Period" : "Período") {
            ForEach([1, 7, 30], id: \.self) { value in Button(label(value)) { withAnimation(.smooth) { days = value; hovered = nil } } }
        }
    }
    @ViewBuilder private var buttons: some View {
        GlassIconButton(symbol: "arrow.clockwise", label: en ? "Refresh now" : "Atualizar agora") { Task { await usage.refreshNow(codex: codex) } }
            .disabled(usage.isReadingAll).opacity(usage.isReadingAll ? 0.5 : 1)
        GlassIconButton(symbol: "arrow.up.right", label: en ? "Models, projects, prices and connections" : "Modelos, projetos, preços e conexões") { details = true }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(en ? "AI usage" : "Uso de IA").font(.system(size: 44, weight: .thin))
                    Text(usage.isReadingAll ? (en ? "Updating…" : "Atualizando…") : usage.activityUpdatedAt.map { date in
                        let time = date.formatted(date: .omitted, time: .shortened)
                        return en ? "Updated at \(time) · every 10 minutes" : "Atualizado às \(time) · a cada 10 minutos"
                    } ?? "Codex, Claude Code e Antigravity").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                filters
                buttons
            }.cascade(0)
            // Uma grade só, de três colunas: toda linha tem a mesma altura e as mesmas bordas.
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    tokensTile.cascade(1)
                    costTile.cascade(2)
                    KPITile(label: en ? "Working now" : "Trabalhando agora", symbol: "terminal", value: Double(working.count), loading: loading, minHeight: 150) {
                        Text(working.isEmpty ? (en ? "No agent running." : "Nenhum agente rodando.") : working.prefix(2).map { "\($0.provider.title) · \($0.project)" }.joined(separator: "\n"))
                            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(2).frame(height: 40, alignment: .bottomLeading)
                    }.cascade(3)
                }.frame(height: 164)
                GridRow { usageBars.gridCellColumns(2); providerRing }.frame(height: 236)
                GridRow {
                    ranking(en ? "Models" : "Modelos", models)
                    ranking(en ? "Projects" : "Projetos", projects)
                    limits
                }.frame(height: 226)
            }
        }
    }
    private var tokensTile: some View {
                    KPITile(label: "Tokens", symbol: "number", value: total > 0 ? Double(total) : nil, decimals: 0, loading: loading, emptyText: en ? "No use yet" : "Sem uso ainda", minHeight: 150, compact: true) {
                        AreaSpark(values: bars.map { Double($0.1) }, height: 40)
                    }
    }
    private var costTile: some View {
                    KPITile(label: en ? "Estimated cost" : "Custo estimado", symbol: "dollarsign", value: summary.costUSD.map { NSDecimalNumber(decimal: DisplayUnits().convert(Decimal($0), from: .usd)).doubleValue }, decimals: 2, unit: DisplayUnits().shown(from: .usd).symbol, loading: loading, emptyText: en ? "No estimate yet" : "Sem estimativa", minHeight: 150) {
                        AreaSpark(values: summary.costByDay, height: 40).opacity(days > 1 ? 1 : 0)
                    }
    }

    private func label(_ value: Int) -> String { value == 1 ? (en ? "Today" : "Hoje") : en ? "\(value) days" : "\(value) dias" }

    private func choose(_ value: AIProvider?) { withAnimation(.smooth) { provider = value; hovered = nil } }

    private func filter<Items: View>(_ title: String, hint: String, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            HStack(spacing: 6) { Text(title); Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)) }
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.ink)
                .padding(.horizontal, 14).frame(height: 34).glassPanel(radius: 12)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(hint).accessibilityLabel("\(hint): \(title)")
    }

    private func card<Content: View>(_ title: String, trailing: String? = nil, order: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                PageTitle(title)
                Spacer(minLength: 8)
                if let trailing { Text(trailing).font(.system(size: 12)).monospacedDigit().foregroundStyle(CompanionStyle.muted).lineLimit(1) }
            }
            content()
        }
        .padding(fit.widget ? 16 : 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).modifier(UsageSurface(widget: fit.widget)).cascade(order)
    }

    /// Cor presa à IA, nunca à posição: filtrar não repinta ninguém.
    private func tint(_ item: AIProvider) -> Color {
        switch item { case .codex: CompanionStyle.accent; case .claude: CompanionStyle.edge.opacity(0.8); case .antigravity: CompanionStyle.edge.opacity(0.4) }
    }

    private var providerRing: some View {
        let share = everyone.byProvider, sum = max(everyone.total, 1)
        return card(en ? "By provider" : "Por provedor", order: 5) {
            HStack(spacing: 8) {
                ZStack {
                    ForEach(Array(share.enumerated()), id: \.offset) { index, item in
                        let size = 92 - CGFloat(index) * 26
                        let chosen = provider == nil || provider == item.0
                        Circle().stroke(CompanionStyle.edge.opacity(0.06), lineWidth: 10).frame(width: size, height: size)
                        Circle().trim(from: 0, to: grown ? CGFloat(Double(item.1) / Double(sum)) : 0)
                            .stroke(tint(item.0), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90)).frame(width: size, height: size)
                            .opacity(item.1 == 0 ? 0 : chosen ? 1 : 0.25)
                            .animation(reduceMotion ? nil : .spring(duration: 1.0, bounce: 0.1).delay(0.2 + Double(index) * 0.12), value: grown)
                    }
                }.frame(width: 102, height: 102).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(share, id: \.0) { item in
                        Button { choose(provider == item.0 ? nil : item.0) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Circle().fill(tint(item.0)).frame(width: 7, height: 7)
                                    Text(item.0.title).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).lineLimit(1).fixedSize()
                                }
                                Text((Double(item.1) / Double(sum)).formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 20, weight: .light)).monospacedDigit()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
                            .background(CompanionStyle.edge.opacity(provider == item.0 ? 0.1 : 0), in: SoftRect()).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(provider == item.0 ? .isSelected : [])
                        .help(en ? "Show only \(item.0.title)" : "Ver só \(item.0.title)")
                    }
                }
            }.frame(maxHeight: .infinity)
        }
    }

    private var usageBars: some View {
        let data = bars, unit: Calendar.Component = days > 1 ? .day : .hour
        let current = days > 1 ? today : Calendar.current.dateInterval(of: .hour, for: .now)?.start ?? today
        let shown = data.last { $0.0 <= (hovered ?? current) } ?? data.last
        let step = days > 7 ? 5 : days > 1 ? 1 : 4
        let ticks = data.enumerated().filter { (data.count - 1 - $0.offset) % step == 0 }.map { $0.element.0.addingTimeInterval(days > 1 ? 43_200 : 1_800) } // meio da barra: o rótulo fica embaixo dela
        let end = Calendar.current.date(byAdding: unit, value: 1, to: data.last?.0 ?? today) ?? today
        return card(days > 1 ? (en ? "Usage by day" : "Uso por dia") : (en ? "Usage by hour" : "Uso por hora"),
                    trailing: shown.map { "\(moment($0.0, current: current)) · \(compact($0.1))" }, order: 4) {
            Chart(data, id: \.0) { item in
                BarMark(x: .value("Quando", item.0, unit: unit), y: .value("Tokens", Double(item.1)), width: .ratio(days == 7 ? 0.34 : 0.6))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    .foregroundStyle(item.0 == shown?.0 ? CompanionStyle.accent : CompanionStyle.edge.opacity(0.4))
            }
            .chartYScale(domain: 0...Double(max(data.map(\.1).max() ?? 1, 1)))
            .chartXScale(domain: (data.first?.0 ?? today)...end)
            .chartYAxis(.hidden)
            .chartXSelection(value: $hovered)
            .chartXAxis(.hidden)
            // As barras crescem como imagem: animar os valores refazia o gráfico inteiro a cada quadro.
            .chartPlotStyle { plot in plot.scaleEffect(y: grown ? 1 : 0.001, anchor: .bottom) }
            // Rótulos à mão: os do eixo começam no traço em vez de centralizar na barra.
            .chartOverlay { proxy in
                GeometryReader { space in
                    if let plot = proxy.plotFrame {
                        let area = space[plot]
                        ForEach(ticks, id: \.self) { tick in
                            if let x = proxy.position(forX: tick) {
                                Text(tick, format: days > 7 ? .dateTime.day().month(.abbreviated) : days > 1 ? .dateTime.weekday(.abbreviated) : .dateTime.hour())
                                    .font(.system(size: 11)).foregroundStyle(CompanionStyle.muted).fixedSize()
                                    .position(x: area.minX + min(x, area.width - (days > 7 ? 24 : 8)), y: area.maxY + 11)
                            }
                        }
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
            .padding(.bottom, 18)
            .frame(maxHeight: .infinity)
            .overlay {
                if total == 0 && !loading {
                    Text(en ? "No AI use in this period" : "Nenhum uso de IA neste período").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                }
            }
        }
    }

    private func moment(_ date: Date, current: Date) -> String {
        if date == current { return days > 1 ? (en ? "Today" : "Hoje") : (en ? "This hour" : "Esta hora") }
        let locale = Locale(identifier: en ? "en" : "pt-BR")
        return days > 1 ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)) : date.formatted(.dateTime.hour().minute().locale(locale))
    }

    private func ranking(_ title: String, _ rows: [(String, Int64)]) -> some View {
        let top = Double(max(rows.first?.1 ?? 1, 1))
        return card(title, order: 6) {
            if rows.isEmpty { Text(en ? "Nothing in this period." : "Nada neste período.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
            VStack(spacing: 12) {
                ForEach(rows, id: \.0) { row in
                    VStack(spacing: 5) {
                        HStack {
                            Text(LocalizedStringKey(row.0)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(compact(row.1)).monospacedDigit().foregroundStyle(CompanionStyle.muted).fixedSize()
                        }.font(.system(size: 13))
                        meter(Double(row.1) / top, color: CompanionStyle.edge.opacity(0.5))
                    }.help(row.0)
                }
            }
        }
    }

    private func meter(_ value: Double, color: Color) -> some View {
        GeometryReader { space in
            Capsule().fill(CompanionStyle.edge.opacity(0.08)).overlay(alignment: .leading) {
                Capsule().fill(color).frame(width: value > 0 ? max(4, space.size.width * min(value, 1) * (grown ? 1 : 0)) : 0)
            }
        }.frame(height: 4).accessibilityHidden(true)
    }

    private struct Allowance: Identifiable { let id: String; let used: Double; let resets: Date? }
    private func allowances(_ item: AIProvider) -> [Allowance] {
        func make(_ name: String, _ used: Double?, _ reset: TimeInterval?) -> Allowance? {
            used.map { Allowance(id: name, used: $0 / 100, resets: reset.map { Date(timeIntervalSince1970: $0) }) }
        }
        let short = en ? "5 hours" : "5 horas", week = en ? "Week" : "Semana"
        switch item {
        case .codex:
            return [make(short, codex.bucket?.primary?.usedPercent, codex.bucket?.primary?.resetsAt), make(week, codex.bucket?.secondary?.usedPercent, codex.bucket?.secondary?.resetsAt)].compactMap { $0 }
        case .claude:
            let report = usage.effectiveClaudeReport
            return [make(short, report?.primary?.usedPercent, report?.primary?.resetsAt), make(week, report?.secondary?.usedPercent, report?.secondary?.resetsAt)].compactMap { $0 }
        case .antigravity:
            guard let report = usage.effectiveAntigravityReport else { return [] }
            let windows = report.scoped ?? [report.primary, report.secondary].compactMap { $0 }
            // A janela mais apertada é a que vai parar o trabalho primeiro.
            return windows.max { $0.usedPercent < $1.usedPercent }.flatMap { make($0.scope ?? (en ? "Allowance" : "Cota"), $0.usedPercent, $0.resetsAt) }.map { [$0] } ?? []
        }
    }

    private var limits: some View {
        let shown = provider.map { [$0] } ?? AIProvider.allCases
        return card(en ? "Limits" : "Limites", order: 7) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(shown) { item in
                    let rows = allowances(item)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(item.title)
                            Spacer(minLength: 8)
                            if rows.isEmpty { Text(en ? "No reading" : "Sem leitura").foregroundStyle(CompanionStyle.muted) }
                        }.font(.system(size: 13))
                        if provider == nil {
                            // Lado a lado cabem as três IAs; filtrando, cada limite ganha a linha inteira.
                            if !rows.isEmpty { HStack(alignment: .top, spacing: 14) { ForEach(rows) { allowance($0) } } }
                        } else { VStack(spacing: 16) { ForEach(rows) { allowance($0, wide: true) } }.padding(.top, 6) }
                    }
                }
            }
        }
    }

    private func allowance(_ row: Allowance, wide: Bool = false) -> some View {
        let reset = row.resets.map { date in
            let locale = Locale(identifier: en ? "en" : "pt-BR")
            return Calendar.current.isDateInToday(date) ? date.formatted(.dateTime.hour().minute().locale(locale)) : date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(locale))
        }
        let percent = row.used.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.id).foregroundStyle(CompanionStyle.muted).lineLimit(1)
                Spacer(minLength: 4)
                Text(percent).monospacedDigit().fixedSize()
            }.font(.system(size: wide ? 13 : 11))
            meter(row.used, color: row.used >= 0.9 ? .orange : CompanionStyle.accent)
            if wide, let reset { Text(en ? "Resets \(reset)" : "Renova \(reset)").font(.system(size: 11)).foregroundStyle(CompanionStyle.muted) }
        }
        .help(reset.map { en ? "Resets \($0)" : "Renova \($0)" } ?? row.id)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.id): \(percent)")
    }

    private func compact(_ value: Int64) -> String {
        Double(value).formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(Locale(identifier: en ? "en" : "pt-BR")))
    }
}

/// O cartão da página de IA, menor no widget.
private struct UsageSurface: ViewModifier {
    let widget: Bool
    func body(content: Content) -> some View { content.glassPanel(radius: widget ? 18 : 24) }
}
