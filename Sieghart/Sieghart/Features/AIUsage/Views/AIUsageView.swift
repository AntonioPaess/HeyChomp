import SwiftUI
import Charts

private enum UsagePeriod: String, CaseIterable { case today = "Today", week = "This week", month = "This month"
    var start: Date {
        Calendar.current.dateInterval(of: self == .today ? .day : self == .week ? .weekOfYear : .month, for: .now)?.start ?? .now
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
    private var providers: [AIProvider] { usage.usedProviders(codex: codex) }
    var showsHeader = true
    var onOpenRoom: (() -> Void)?
    init(initialHour: Int? = nil, showsHeader: Bool = true, onOpenRoom: (() -> Void)? = nil) { self.showsHeader = showsHeader; self.onOpenRoom = onOpenRoom; _selectedHour = State(initialValue: initialHour) }
    private var points: [AIUsagePoint] { usage.analytics.filtered(provider: provider, since: period.start) }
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
        let input = points.reduce(Int64(0)) { $0 + $1.input }, output = points.reduce(Int64(0)) { $0 + $1.output }, cache = points.reduce(Int64(0)) { $0 + $1.cached }
        let estimate = usage.estimate(points, provider: provider)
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
            (points.isEmpty ? Text("No token records for this period") : Text("\(short(input + output)) tokens · \(input > 0 ? Int(Double(cache) / Double(input) * 100) : 0)% input cache"))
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
        let today = usage.analytics.filtered(provider: provider, since: Calendar.current.startOfDay(for: .now))
        let hours = (0..<24).map { hour in today.filter { Calendar.current.component(.hour, from: $0.date) == hour }.reduce(Int64(0)) { $0 + $1.total } }
        return VStack(alignment: .leading, spacing: dense ? 5 : 16) {
            HStack { Label("Trend", systemImage: "chart.bar.xaxis").font(heading); Spacer(); (today.isEmpty ? Text("Today · No records") : Text("Today · \(short(hours.reduce(0, +))) tokens")).font(detail).foregroundStyle(CompanionStyle.muted) }
            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<24, id: \.self) { hour in
                        let value = hours[hour], peak = max(1, hours.max() ?? 0)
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
            let selection = selectedHour.map { hour in today.filter { Calendar.current.component(.hour, from: $0.date) == hour } } ?? []
            VStack(alignment: .leading, spacing: dense ? 2 : 5) {
                Text(selectedHour.map { String(format: "%02d:00–%02d:00 · %@ tokens", $0, $0 + 1, hours[$0].formatted()) } ?? String(localized: "Hover or select an hour to see its tokens and value.")).font(dense ? .system(size: 9, weight: .semibold) : .caption.weight(.semibold))
                Text(selectedHour == nil ? String(localized: "Input · Output · Cache read · API equivalent") : String(localized: "Input \(selection.reduce(0) { $0 + $1.input }.formatted()) · Output \(selection.reduce(0) { $0 + $1.output }.formatted()) · Cache \(selection.reduce(0) { $0 + $1.cached }.formatted()) · \(selection.isEmpty ? "$0.00" : usage.estimate(selection, provider: provider).label)"))
                    .font(dense ? .system(size: 8) : .caption2).foregroundStyle(CompanionStyle.muted)
            }.frame(height: dense ? 25 : 42, alignment: .topLeading).accessibilityElement(children: .combine)
        }.companionCard(height: dense ? 144 : nil, padding: cardPadding)
    }
    private func ranking(_ title: String, symbol: String, key: KeyPath<AIUsagePoint, String>) -> some View {
        let isModels = title == "Models"
        let grouped = Dictionary(grouping: points) { point -> String in
            let raw = point[keyPath: key]
            return isModels ? modelName(raw) : raw
        }
        let groups: [(String, Int64)] = grouped.map { name, values in (name, values.reduce(Int64(0)) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }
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
            .help(title == "Models" && points.contains(where: { $0.model == "Unknown model" }) ? "Model not recorded: the source has no model metadata. These tokens remain in totals." : "\(title) · \(period.rawValue)")
    }
    private var daily: [Date: Int64] {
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
                Text("\(usage.accountRefreshFailed ? "Last account reading" : "Account updated") \(updated.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(usage.accountRefreshFailed ? .orange : CompanionStyle.muted)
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
    private func modelName(_ model: String) -> String {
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
            Text("\(Int(window.usedPercent.rounded()))% used").font(.caption).monospacedDigit()
            ProgressView(value: window.usedPercent, total: 100).accessibilityLabel("Allowance used")
            if let reset = window.resetsAt {
                Text("Resets " + Date(timeIntervalSince1970: reset).formatted(date: .abbreviated, time: .shortened)).font(.caption2)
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
    @State private var days = 7
    @State private var details = false
    @State private var grown = false
    private var since: Date { Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: .now)) ?? .now }
    private var points: [AIUsagePoint] { usage.analytics.points.filter { $0.date >= since } }
    private var total: Int64 { points.reduce(0) { $0 + $1.total } }
    private var byProvider: [(AIProvider, Int64)] {
        AIProvider.allCases.map { provider in (provider, points.filter { $0.provider == provider }.reduce(0) { $0 + $1.total }) }
    }
    private var byDay: [(Date, Int64)] {
        let calendar = Calendar.current
        return (0..<days).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: since) ?? since
            return (day, points.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.total })
        }
    }
    private var costUSD: Double? {
        let estimates = AIProvider.allCases.map { provider in usage.estimate(points.filter { $0.provider == provider }, provider: provider) }
        guard estimates.contains(where: \.hasValue) else { return nil }
        return estimates.reduce(0) { $0 + NSDecimalNumber(decimal: $1.usd).doubleValue }
    }
    /// First read still running and nothing saved yet: show the structure in grey.
    private var loading: Bool { usage.hasPendingRead && usage.analytics.points.isEmpty }
    private var sessions: Int { usage.analytics.work.filter { $0.startedAt >= since }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(en ? "AI usage" : "Uso de IA").font(.system(size: 44, weight: .thin))
                    Text("Codex, Claude Code e Antigravity").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                }
                Spacer()
                Menu {
                    ForEach([1, 7, 30], id: \.self) { value in Button(label(value)) { withAnimation(.smooth) { days = value } } }
                } label: {
                    HStack(spacing: 6) { Text(label(days)); Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)) }
                        .font(.system(size: 13)).foregroundStyle(CompanionStyle.ink)
                        .padding(.horizontal, 14).frame(height: 34).glassPanel(radius: 17)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                GlassIconButton(symbol: "arrow.up.right", label: en ? "Models, projects, prices and connections" : "Modelos, projetos, preços e conexões") { details = true }
            }.cascade(0)
            HStack(spacing: 14) {
                KPITile(label: "Tokens", symbol: "number", value: total > 0 ? Double(total) : nil, decimals: 0,
                        chip: total > 0 ? (en ? "Rising" : "Subindo") : nil, loading: loading, emptyText: en ? "No use yet" : "Sem uso ainda", minHeight: 150, compact: true) {
                    AreaSpark(values: byDay.map { Double($0.1) }, height: 40)
                }.cascade(1)
                KPITile(label: en ? "Estimated cost" : "Custo estimado", symbol: "dollarsign", value: costUSD, decimals: 2, unit: "US$", loading: loading, emptyText: en ? "No estimate yet" : "Sem estimativa", minHeight: 150) {
                    AreaSpark(values: byDay.map { Double($0.1) }, height: 40)
                }.cascade(2)
                KPITile(label: en ? "Sessions" : "Sessões", symbol: "terminal", value: sessions > 0 ? Double(sessions) : nil, loading: loading, emptyText: en ? "No sessions" : "Sem sessões", minHeight: 150) {
                    AreaSpark(values: byDay.map { day in Double(usage.analytics.work.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: day.0) }.count) }, height: 40)
                }.cascade(3)
            }
            .frame(height: 160)
            // Everything fits the default window: ring, daily bars and the two limits side by side.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) { providerRing.frame(width: 340); dailyBars; limits.frame(width: 210).cascade(6) }
                VStack(spacing: 14) { HStack(alignment: .top, spacing: 14) { providerRing; limits.frame(width: 210).cascade(6) }; dailyBars }
            }
        }
        .foregroundStyle(CompanionStyle.ink)
        .onAppear { if preview || reduceMotion { grown = true } else { withAnimation(.spring(duration: 0.8, bounce: 0.15).delay(0.2)) { grown = true } } }
        .sheet(isPresented: $details) {
            VStack(spacing: 12) {
                HStack { Spacer(); Button(en ? "Done" : "Concluído") { details = false }.buttonStyle(CompanionButtonStyle()) }
                ScrollView { AIUsageView(showsHeader: false, onOpenRoom: onOpenRoom) }
            }.padding(20).frame(width: 820, height: 640).background(Color.black)
        }
    }

    private func label(_ value: Int) -> String { value == 1 ? (en ? "Today" : "Hoje") : en ? "\(value) days" : "\(value) dias" }

    private var providerRing: some View {
        let share = byProvider
        let sum = max(share.reduce(0) { $0 + $1.1 }, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text(en ? "By provider" : "Por provedor").font(.system(size: 20, weight: .light))
            Text(en ? "Tokens in the period" : "Tokens no período").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            HStack(spacing: 22) {
                ZStack {
                    ForEach(Array(share.enumerated()), id: \.offset) { index, item in
                        let radius = 62 - CGFloat(index) * 15
                        Circle().stroke(Color.white.opacity(0.06), lineWidth: 10).frame(width: radius * 2, height: radius * 2)
                        Circle().trim(from: 0, to: grown ? CGFloat(Double(item.1) / Double(sum)) : 0)
                            .stroke(index == 0 ? CompanionStyle.accent : Color.white.opacity(index == 1 ? 0.75 : 0.45), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: radius * 2, height: radius * 2)
                            .shadow(color: index == 0 ? CompanionStyle.accent.opacity(0.5) : .clear, radius: 6)
                            .animation(reduceMotion ? nil : .spring(duration: 1.0, bounce: 0.1).delay(0.2 + Double(index) * 0.12), value: grown)
                    }
                    VStack(spacing: 0) {
                        Text(total > 0 ? compact(total) : (en ? "no use" : "sem uso")).font(.system(size: total > 0 ? 20 : 12, weight: .light)).monospacedDigit()
                            .foregroundStyle(total > 0 ? CompanionStyle.ink : CompanionStyle.muted)
                        Text("TOKENS").font(.system(size: 9, weight: .medium)).tracking(1.4).foregroundStyle(CompanionStyle.muted)
                    }
                }.frame(width: 132, height: 132)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(share.enumerated()), id: \.offset) { index, item in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 6) {
                                Circle().fill(index == 0 ? CompanionStyle.accent : Color.white.opacity(index == 1 ? 0.75 : 0.45)).frame(width: 7, height: 7)
                                Text(item.0.title).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                            }
                            if total > 0 { CountingNumber(value: Double(item.1) * 100 / Double(sum), size: 24, unit: "%") }
                            else { Text("0%").font(.system(size: 24, weight: .thin)).foregroundStyle(CompanionStyle.muted.opacity(0.6)) }
                        }
                    }
                }
            }.padding(.top, 10)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassPanel(radius: 24).cascade(4)
    }

    private var dailyBars: some View {
        let data = byDay
        let today = data.last
        return VStack(alignment: .leading, spacing: 4) {
            Text(en ? "Usage by day" : "Uso por dia").font(.system(size: 20, weight: .light))
            Text(en ? "Tokens per day" : "Tokens por dia").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            Chart(Array(data.enumerated()), id: \.offset) { index, item in
                BarMark(x: .value("Dia", item.0, unit: .day), y: .value("Tokens", grown ? max(Double(item.1), total > 0 ? 0 : 1) : 0), width: .fixed(days > 7 ? 6 : 12))
                    .clipShape(Capsule())
                    .foregroundStyle(index == data.count - 1 ? AnyShapeStyle(CompanionStyle.accent) : AnyShapeStyle(Color.white.opacity(total > 0 ? 0.45 : 0.12)))
                    .annotation(position: .top, spacing: 6) {
                        if index == data.count - 1, let today, total > 0, grown {
                            Text("\(en ? "Today" : "Hoje") · \(compact(today.1))").font(.system(size: 11, weight: .medium)).foregroundStyle(.black.opacity(0.85))
                                .padding(.horizontal, 8).frame(height: 22).background(Color.white.opacity(0.9), in: SoftRect())
                        }
                    }
            }
            .chartYScale(domain: 0...Double(max(data.map(\.1).max() ?? 1, 1)) * 1.25)
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: days > 7 ? 5 : 1)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)).foregroundStyle(CompanionStyle.muted) } }
            .frame(height: 150).padding(.top, 8)
            .overlay {
                if total == 0 && !loading {
                    Text(en ? "No AI use in this period" : "Nenhum uso de IA neste período").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                        .padding(.horizontal, 12).frame(height: 28).glassPanel(radius: 14)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassPanel(radius: 24).cascade(5)
    }

    private var limits: some View {
        let primary = codex.bucket?.primary, secondary = codex.bucket?.secondary
        let reset = (primary?.resetsAt ?? secondary?.resetsAt).map { Date(timeIntervalSince1970: $0).formatted(.dateTime.hour().minute()) }
        let empty = en ? "Connect Codex" : "Conecte o Codex"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(en ? "Limits" : "Limites").font(.system(size: 20, weight: .light))
                Spacer()
                if let reset { DashChip(text: en ? "resets \(reset)" : "renova \(reset)") }
            }
            Text("Codex").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
            VStack(spacing: 4) {
                ArcGauge(fraction: primary?.usedPercent.map { $0 / 100 }, caption: en ? "5 HOURS" : "5 HORAS", size: 104, emptyText: empty)
                ArcGauge(fraction: secondary?.usedPercent.map { $0 / 100 }, caption: en ? "WEEKLY" : "SEMANAL", size: 104, emptyText: empty)
            }.frame(maxWidth: .infinity).padding(.top, 8)
        }
        .padding(18).glassPanel(radius: 24)
    }

    private func compact(_ value: Int64) -> String {
        Double(value).formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(Locale(identifier: en ? "en" : "pt-BR")))
    }
}
