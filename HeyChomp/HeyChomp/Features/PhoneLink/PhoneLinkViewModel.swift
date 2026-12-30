import CoreImage.CIFilterBuiltins
import Foundation
import SwiftUI

/// A ligação com o iPhone, do lado do Mac. Desligada até a pessoa mostrar o código e o iPhone ler.
@MainActor
final class PhoneLinkViewModel: ObservableObject {
    static let shared = PhoneLinkViewModel()

    enum Phase: Equatable { case off, showing, on, failed }

    @Published private(set) var phase = Phase.off
    /// O par à mostra. Guardado em vez do texto: gerar o texto de novo pode trocar a ordem dos campos.
    @Published private(set) var offer: LinkPairing? { didSet { code = offer?.code } }
    private(set) var code: String?
    @Published private(set) var lastSeen: Date?
    /// A última vez que o iPhone ou o relógio viram a pessoa andando ou de pé. Só na memória.
    private(set) var movedAt: Date?
    @Published private(set) var phone: String { didSet { defaults.set(phone, forKey: Self.phoneKey) } }
    private static let phoneKey = "link.phone"

    var usage: (@MainActor () -> MacUsage)?
    private var server: LinkServer?
    private var pending: LinkServer?
    private var expiry: Task<Void, Never>?
    private let health: HealthViewModel
    private let defaults: UserDefaults
    private let saveKey: (LinkPairing) -> Bool, clearKey: () -> Void

    init(health: HealthViewModel = .shared, defaults: UserDefaults = .standard, saveKey: @escaping (LinkPairing) -> Bool = LinkKeychain.save, clearKey: @escaping () -> Void = { LinkKeychain.clear() }) {
        self.health = health; self.defaults = defaults; self.saveKey = saveKey; self.clearKey = clearKey
        phone = defaults.string(forKey: Self.phoneKey) ?? ""
    }

    /// Ao abrir o app. Sem iPhone ligado, nem o Keychain é consultado.
    func start() {
        guard !phone.isEmpty, server == nil, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard let pairing = LinkKeychain.load() else { phase = .failed; return }
        Task {
            guard let server = await listen(pairing, answer: { [weak self] in await self?.reply($0) }) else { phase = .failed; return }
            self.server = server; phase = .on
        }
    }

    /// Mostra um código novo por cinco minutos. O iPhone de antes só sai quando o novo entra.
    func showCode() {
        hideCode()
        guard let pairing = LinkPairing.make(mac: Self.macName) else { phase = .failed; return }
        offer = pairing; phase = .showing
        expiry = Task {
            pending = await listen(pairing) { [weak self] in await self?.accept($0, pairing) }
            guard !Task.isCancelled else { pending?.stop(); pending = nil; return }
            if pending == nil { hideCode(); phase = .failed; return }
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { hideCode() }
        }
    }

    func hideCode() {
        expiry?.cancel(); expiry = nil
        pending?.stop(); pending = nil
        offer = nil
        if phase != .off { phase = server == nil ? .off : .on }
    }

    /// Desliga, esquece a chave e apaga a saúde que veio do iPhone.
    func unlink() {
        hideCode()
        server?.stop(); server = nil
        clearKey()
        health.erase()
        phone = ""; lastSeen = nil; movedAt = nil; phase = .off
    }

    private func listen(_ pairing: LinkPairing, answer: @escaping @Sendable (LinkRequest) async -> LinkReply?) async -> LinkServer? {
        guard let server = try? LinkServer(pairing, answer: answer), await server.start() != nil else { return nil }
        return server
    }

    /// O primeiro pedido com a chave do código na tela: é o iPhone que acabou de ler.
    private func accept(_ request: LinkRequest, _ pairing: LinkPairing) -> LinkReply? {
        if offer == pairing {
            guard let pending else { return nil }
            guard saveKey(pairing) else { hideCode(); phase = .failed; return nil }
            server?.stop(); server = pending; self.pending = nil
            expiry?.cancel(); expiry = nil; offer = nil
            phone = Self.short(request.device); phase = .on
        }
        return reply(request)
    }

    private func reply(_ request: LinkRequest) -> LinkReply {
        lastSeen = .now
        movedAt = request.movedAt
        let name = Self.short(request.device)
        if !name.isEmpty, phone != name { phone = name }
        // Apagar só vale quando apagou de fato; o iPhone repete até dar certo.
        let took = request.health.map { let receipt = health.receive($0); return receipt == .saved || receipt == .older && !$0.isEmpty } ?? false
        return LinkReply(mac: Self.macName, usage: usage?(), tookHealth: took)
    }

    private static func short(_ name: String) -> String { let clean = name.trimmingCharacters(in: .whitespacesAndNewlines); return clean.isEmpty ? "iPhone" : String(clean.prefix(60)) }
    static var macName: String { Host.current().localizedName ?? "Mac" }
}

extension MacUsage {
    @MainActor
    static func now(projects: ProjectsViewModel, ai: AIUsageViewModel, codex: CodexUsageViewModel, at now: Date = .now) -> MacUsage {
        let en = AppLanguage.english
        let whole = [("equipe", "", nil as Decimal?, projects.team, Dictionary(uniqueKeysWithValues: LocalChatPersona.allCases.map { ($0.rawValue, $0.title) }))]
            + projects.book.projects.map { project in (project.id, project.name, project.monthlyLimit, project.history, Dictionary(project.bots.map { ($0.id, $0.name) } + [(LocalChatPersona.ada.rawValue, LocalChatPersona.ada.title)]) { first, _ in first }) }
        let months = whole.map { ProjectUsage($0.3, month: now) }, total = months.reduce(Decimal(0)) { $0 + $1.brl }
        let groups = zip(whole, months).map { source, usage in
            func share(_ id: String, _ name: String, _ brl: Decimal, _ answers: Int, _ tokens: Int) -> Share {
                Share(name: name, value: brl > 0 ? UsageText.money(brl) : en ? "no price" : "sem preço", part: ratio(brl, usage.brl), answers: answers, tokens: tokens, id: id)
            }
            return Group(id: source.0, name: source.1, value: UsageText.total(usage, en), part: ratio(usage.brl, total), answers: usage.answers,
                         limit: source.2.map { DisplayUnits().round($0, from: .brl) }, limitPart: source.2.map { ratio(usage.brl, $0) },
                         bots: usage.bots.map { share($0.id, source.4[$0.id] ?? (en ? "Deleted bot" : "Bot apagado"), $0.brl, $0.answers, $0.tokens) },
                         models: usage.lines.map { share($0.id, UsageText.model($0.ref), $0.brl, $0.answers, $0.tokens) },
                         days: usage.days.map { NSDecimalNumber(decimal: $0).doubleValue },
                         jobs: source.3.prefix(15).map { run in
                             Job(id: run.id, title: String(run.request.replacingOccurrences(of: "\n", with: " ").prefix(90)), who: source.4[run.bot] ?? (en ? "Deleted bot" : "Bot apagado"), date: run.date,
                                 value: run.brl > 0 ? UsageText.money(run.brl) : run.failed ? (en ? "failed" : "falhou") : en ? "no price" : "sem preço")
                         })
        }
        var limits: [Limit] = []
        func add(_ provider: String, _ window: CodexQuotaWindow?, _ scope: String? = nil, known: Bool = true) {
            guard let window, let used = window.usedPercent, used.isFinite, window.resetDate.map({ $0 > now }) ?? true else { return }
            limits.append(Limit(provider: provider, minutes: known ? window.windowDurationMins : nil, scope: scope, used: min(1, max(0, used / 100)), resetsAt: window.resetDate))
        }
        add(AIProvider.codex.title, codex.bucket?.primary); add(AIProvider.codex.title, codex.bucket?.secondary)
        for (name, report) in [(AIProvider.claude.title, ai.effectiveClaudeReport), (AIProvider.antigravity.title, ai.effectiveAntigravityReport)] {
            guard let report else { continue }
            for item in [report.primary, report.secondary].compactMap({ $0 }) + (report.scoped ?? []) { add(name, item.window, item.scope, known: item.durationKnown ?? true) }
        }
        let unknown = total == 0 && months.contains(where: \.unknown)
        return MacUsage(updatedAt: now, month: now, total: unknown ? (en ? "Not measured" : "Não medido") : UsageText.money(total), answers: months.reduce(0) { $0 + $1.answers },
                        groups: groups.filter { $0.answers > 0 || !$0.jobs.isEmpty || !$0.name.isEmpty }.sorted { $0.part > $1.part }, limits: limits,
                        panes: ai.analytics.points.isEmpty && ai.hasPendingRead ? nil : panes(ai, at: now),
                        working: ai.analytics.work.filter { $0.isCurrent(at: now) }.prefix(4).map { Work(provider: $0.provider.title, project: $0.project) }, readAt: ai.activityUpdatedAt)
    }

    /// As mesmas contas da página do Mac, para os dois lados darem o mesmo número. Guardadas até os registros,
    /// o dia ou a moeda mudarem: o iPhone pergunta a cada meio minuto.
    @MainActor
    static func panes(_ ai: AIUsageViewModel, at now: Date, calendar: Calendar = .current) -> [Pane] {
        let today = calendar.startOfDay(for: now), units = DisplayUnits()
        return ai.phonePanes.value("panes", "\(ai.dataRevision)|\(today.timeIntervalSince1970)|\(units.currency.rawValue)|\(AppLanguage.english)") {
            let oldest = calendar.date(byAdding: .day, value: -29, to: today) ?? today, recent = ai.analytics.points.filter { $0.date >= oldest }
            return ([nil] + AIProvider.allCases.map(Optional.some)).flatMap { provider -> [Pane] in
                let points = provider.map { chosen in recent.filter { $0.provider == chosen } } ?? recent
                return [1, 7, 30].map { days in
                    let since = calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today
                    let sum = UsagePeriodSummary(points: points, days: days, today: today, calendar: calendar) { ai.estimate($0, provider: $1) }
                    func rank(_ name: (AIUsagePoint) -> String) -> [Rank] { UsagePeriodSummary.ranking(points, since: since, limit: 40, name: name).map { Rank(name: $0.0, tokens: $0.1) } }
                    return Pane(days: days, provider: provider?.title, tokens: sum.total, cost: sum.costUSD.map { units.money(Decimal($0), from: .usd) }, start: since,
                                bars: (days > 1 ? sum.byDay : UsagePeriodSummary.byHour(points, today: today, calendar: calendar)).map(\.1), costs: sum.costByDay,
                                shares: sum.byProvider.map { Rank(name: $0.0.title, tokens: $0.1) },
                                models: rank { let name = AIUsageView.modelTitle($0.model); return name == "Model not recorded" && !AppLanguage.english ? "Modelo não informado" : name }, projects: rank { $0.project })
                }
            }
        }
    }

    private static func ratio(_ part: Decimal, _ whole: Decimal) -> Double { whole > 0 ? NSDecimalNumber(decimal: part / whole).doubleValue : 0 }
}

/// A linha "iPhone" em Ajustes, com o código que o iPhone lê.
struct PhoneLinkSetting: View {
    let en: Bool
    @ObservedObject private var link = PhoneLinkViewModel.shared
    @State private var open = false

    var body: some View {
        PageSetting(title: "iPhone", detail: detail) {
            HStack(spacing: 8) {
                if !link.phone.isEmpty { Button(en ? "Unlink" : "Desligar") { link.unlink() }.buttonStyle(IslandActionStyle(height: 28)) }
                Button(link.phone.isEmpty ? (en ? "Link…" : "Ligar…") : (en ? "Link another…" : "Trocar…")) { link.showCode(); open = true }.buttonStyle(IslandActionStyle(height: 28))
                    .popover(isPresented: $open, arrowEdge: .bottom) { sheet }
            }
        }
        .onChange(of: open) { if !open { link.hideCode() } }
    }

    /// Uma linha só: as linhas deste cartão têm altura fixa.
    private var detail: String {
        if link.phase == .failed { return en ? "Could not open the link" : "Não consegui abrir a ligação" }
        guard !link.phone.isEmpty else { return en ? "AI spending and limits, on your phone" : "Gastos e limites de IA no celular" }
        return link.lastSeen.map { (en ? "Linked, seen at " : "Ligado, visto às ") + $0.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) } ?? (en ? "Linked" : "Ligado")
    }

    private var sheet: some View {
        VStack(spacing: 14) {
            if let code = link.code, let dots = LinkDots(code) {
                LinkBall(dots: dots).frame(width: 330, height: 330)
                    .accessibilityElement().accessibilityLabel(en ? "Code to link your iPhone" : "Código para ligar o iPhone")
                Text(en ? "On your iPhone, open HeyChomp, Settings, Mac, and point the camera here. Don't share a picture of this code." : "No iPhone, abra o HeyChomp, Ajustes, Mac, e aponte a câmera para cá. Não mande foto deste código para ninguém.")
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else if link.phase == .on {
                Text(en ? "\(link.phone) is linked." : "\(link.phone) está ligado.").font(.system(size: 14, weight: .medium))
            } else if link.phase == .failed {
                Text(en ? "Allow HeyChomp in System Settings, Privacy & Security, Local Network, and try again." : "Libere o HeyChomp em Ajustes do Sistema, Privacidade e Segurança, Rede Local, e tente de novo.")
                    .font(.system(size: 13)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(en ? "The code expired. Close and try again." : "O código venceu. Feche e tente de novo.").font(.system(size: 13))
            }
        }
        .padding(20).frame(width: 370)
    }
}

/// Os pontos do código, já sem a borda: verdadeiro é ponto escuro.
struct LinkDots {
    let count: Int
    private let dark: [Bool]

    init?(_ code: String) {
        let filter = CIFilter.qrCodeGenerator()
        // Correção máxima: sobra para o Chomp cobrir o meio.
        filter.message = Data(code.utf8); filter.correctionLevel = "H"
        guard let output = filter.outputImage else { return nil }
        let side = Int(output.extent.width)
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        CIContext().render(output, toBitmap: &pixels, rowBytes: side * 4, bounds: output.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let all = (0..<side * side).map { pixels[$0 * 4] < 128 }
        guard let first = all.firstIndex(of: true) else { return nil }
        let edge = first / side, inside = side - 2 * edge
        count = inside
        dark = (0..<inside * inside).map { all[($0 / inside + edge) * side + $0 % inside + edge] }
    }

    func isDark(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < count && y < count && dark[y * count + x] }
    /// Os três cantos por onde a câmera se orienta.
    func isCorner(_ x: Int, _ y: Int) -> Bool { (x < 7 && y < 7) || (x >= count - 7 && y < 7) || (x < 7 && y >= count - 7) }
}

/// Uma bola de pontos com o Chomp no meio. No centro há um código de verdade, que qualquer câmera lê;
/// os pontos de fora só completam a bola e nunca encostam nele.
struct LinkBall: View {
    let dots: LinkDots
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { frame in
            Canvas { context, size in Self.draw(context, size, dots, calm ? 0 : frame.date.timeIntervalSinceReferenceDate) }
        }
        .overlay { GeometryReader { area in AgentPortrait(persona: .sig, size: area.size.width * 0.145).position(x: area.size.width / 2, y: area.size.height / 2) } }
    }

    static func draw(_ g: GraphicsContext, _ size: CGSize, _ dots: LinkDots, _ time: Double) {
        let whole = min(size.width, size.height), middle = CGPoint(x: size.width / 2, y: size.height / 2), radius = whole / 2
        let step = whole * 0.655 / Double(dots.count), start = CGPoint(x: middle.x - step * Double(dots.count) / 2, y: middle.y - step * Double(dots.count) / 2)
        let ink = GraphicsContext.Shading.color(Color(.sRGB, red: 0.01, green: 0.05, blue: 0.03))
        g.fill(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: whole, height: whole)), with: .color(CompanionStyle.accent))
        func dot(_ x: Int, _ y: Int, _ fills: Double, _ context: GraphicsContext) {
            let r = step * fills / 2
            context.fill(Path(ellipseIn: CGRect(x: start.x + (Double(x) + 0.5) * step - r, y: start.y + (Double(y) + 0.5) * step - r, width: r * 2, height: r * 2)), with: ink)
        }
        let hole = whole * 0.082
        for y in 0..<dots.count { for x in 0..<dots.count where dots.isDark(x, y) && !dots.isCorner(x, y) {
            let far = hypot((Double(x) + 0.5 - Double(dots.count) / 2) * step, (Double(y) + 0.5 - Double(dots.count) / 2) * step)
            if far > hole + step * 0.4 { dot(x, y, 0.94, g) }
        } }
        for (x, y) in [(0, 0), (dots.count - 7, 0), (0, dots.count - 7)] {
            let box = CGRect(x: start.x + Double(x) * step, y: start.y + Double(y) * step, width: step * 7, height: step * 7)
            g.stroke(Path(roundedRect: box.insetBy(dx: step / 2, dy: step / 2), cornerRadius: step * 1.9), with: ink, lineWidth: step)
            g.fill(Path(roundedRect: box.insetBy(dx: step * 2, dy: step * 2), cornerRadius: step * 1.1), with: ink)
        }
        // Quatro pontos de folga em volta do código; daí para fora, a bola respira.
        let room = 4, reach = Int(radius / step) + 1, half = dots.count / 2
        for y in (half - reach)...(half + reach) { for x in (half - reach)...(half + reach) {
            guard x < -room || y < -room || x >= dots.count + room || y >= dots.count + room else { continue }
            let far = hypot((Double(x) + 0.5) * step + start.x - middle.x, (Double(y) + 0.5) * step + start.y - middle.y) / radius
            guard far < 0.965 else { continue }
            let seed = LessonMath.noise(Double(x) * 17.3 + Double(y) * 5.1), wave = 0.5 + 0.5 * sin(time * 1.6 + seed * 6.28 + far * 9)
            if seed > 0.35 { dot(x, y, (0.3 + 0.6 * wave) * (1 - 0.5 * pow(far, 6)), g) }
        } }
        g.fill(Path(ellipseIn: CGRect(x: middle.x - hole, y: middle.y - hole, width: hole * 2, height: hole * 2)), with: .color(.black))
    }
}
