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
        phone = ""; lastSeen = nil; phase = .off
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
                        groups: groups.filter { $0.answers > 0 || !$0.jobs.isEmpty || !$0.name.isEmpty }.sorted { $0.part > $1.part }, limits: limits)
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
            if let code = link.code, let image = Self.image(code) {
                Image(decorative: image, scale: 1).interpolation(.none).resizable().frame(width: 220, height: 220).padding(12).background(RoundedRectangle(cornerRadius: 14).fill(.white))
                    .accessibilityLabel(en ? "Code to link your iPhone" : "Código para ligar o iPhone")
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
        .padding(20).frame(width: 290)
    }

    static func image(_ code: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8); filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
