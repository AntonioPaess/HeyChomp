import AppKit
import SwiftUI

/// Onde o Chomp fica na tela (Ajustes › Companheiro). A janela, as páginas e a voz são as
/// mesmas em todos os lugares; muda onde elas nascem e o que fica à vista em repouso.
enum CompanionPlacement: String, CaseIterable, Identifiable, Sendable {
    case notch, bubble, cursor, side, menuBar
    var id: String { rawValue }
    /// Tudo menos a ilha preta colada no topo.
    var floats: Bool { self != .notch }
    func title(_ en: Bool) -> String {
        switch self {
        case .notch: en ? "In the notch" : "No notch"
        case .bubble: en ? "Floating bubble" : "Bolha flutuante"
        case .cursor: en ? "Beside the pointer" : "Junto do cursor"
        case .side: en ? "Side panel" : "Painel lateral"
        case .menuBar: en ? "Menu bar" : "Barra de menus"
        }
    }
    func detail(_ en: Bool) -> String {
        switch self {
        case .notch: en ? "an island that grows when something happens" : "ilha que cresce quando algo acontece"
        case .bubble: en ? "in a corner, drag it anywhere" : "no canto, você arrasta para onde quiser"
        case .cursor: en ? "keeps the pointer company and points at things" : "acompanha o mouse e aponta na tela"
        case .side: en ? "tucked in the edge, opens as you pass" : "encosta na borda e abre ao passar"
        case .menuBar: en ? "discreet, opens a menu on click" : "discreto, abre um menu ao clicar"
        }
    }
}

/// O que a ilha fechada mostra.
enum IslandForm: Equatable { case rest, working, peek, approval, finished }
/// O que o painel aberto mostra na página do companheiro.
enum IslandHomeForm: Equatable { case files, weather, listening, answer, panel }
enum IslandHomeTab: String, CaseIterable, Identifiable { case now, chat, approvals; var id: String { rawValue } }

/// Uma pessoa da equipe trabalhando agora. O progresso só existe quando há etapas contadas.
struct IslandWork: Identifiable, Equatable {
    enum Source: Equatable { case chat(String), task(UUID), cli }
    let id: String
    let persona: LocalChatPersona
    let detail: String
    var startedAt: Date?
    var step: Int?
    var steps: Int?
    let source: Source
    var researching = false
    /// O que a pessoa faz agora, quando o motor conta.
    var gesture: WorkGesture? = nil
    /// Outros trabalhos da mesma pessoa, que não repetem a linha dela.
    var more = 0
    func line(_ en: Bool) -> String { more == 0 ? detail : detail + (en ? " and \(more) more" : " e mais \(more)") }
    /// O pedido com a primeira letra maiúscula, para virar título.
    var title: String { detail.prefix(1).uppercased() + detail.dropFirst() }
    var progress: Double? {
        guard let step, let steps, steps > 0 else { return nil }
        return min(1, max(0, Double(step) / Double(steps)))
    }
    func trailing(at now: Date) -> String {
        if let step, let steps { return "\(step)/\(steps)" }
        guard let startedAt else { return "" }
        let seconds = max(0, Int(now.timeIntervalSince(startedAt)))
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

/// Um pedido que espera o sim ou o não do usuário.
enum IslandApproval: Identifiable, Equatable {
    case engine(ActionRequest)
    case system(PendingSystemConfirmation)
    var id: String {
        switch self {
        case .engine(let request): request.idempotencyKey
        case .system(let pending): "system:\(pending.id)"
        }
    }
    var persona: LocalChatPersona {
        if case .engine(let request) = self { return LocalChatPersona(rawValue: request.agent.id) ?? .sig }
        return .sig
    }
    @MainActor func headline(_ en: Bool) -> String {
        switch self {
        case .engine(let request):
            EnginePermissionCard.headline(request, english: en)
        case .system(let pending): pending.title
        }
    }
    /// O que vai acontecer e com quem. Nunca se aprova só pelo título.
    func detail(_ en: Bool) -> String {
        switch self {
        case .system(let pending): return pending.detail
        case .engine(let request):
            if request.summary.isEmpty { return EnginePermissionCard.place(request, english: en) }
            return request.target.isEmpty || request.summary.contains(request.target) ? request.summary : "\(request.summary) · \(request.target)"
        }
    }
    /// Texto cortado ou que não cabe no aviso só pode ser permitido no cartão completo, depois de lido.
    func fits(_ limit: Int) -> Bool {
        let text = detail(false)
        if case .engine(let request) = self, request.detail != nil { return false }
        return text.count <= limit && !text.contains(where: \.isNewline)
    }
    var needsReading: Bool { !fits(110) }
}

/// Alguém terminou há pouco. Sai sozinho em seis segundos.
struct IslandFinish: Equatable, Identifiable {
    let id: String
    let persona: LocalChatPersona
    let text: String
    let conversationID: String?
    var failed = false
}

struct IslandSnapshot: Equatable {
    var works: [IslandWork] = []
    var approvals: [IslandApproval] = []
    var finish: IslandFinish?
    var timer = false
    var nudge = false
    var awake = false
    var nextEvent: String?
    var response = false
    var listening = false
    /// Quem está trabalhando, sem repetir ninguém.
    var people: [LocalChatPersona] { works.reduce(into: []) { if !$0.contains($1.persona) { $0.append($1.persona) } } }
    var isBusy: Bool { !works.isEmpty || !approvals.isEmpty || finish != nil }
    var previews: Bool { !works.isEmpty || !approvals.isEmpty || timer || nudge }

    @MainActor static func works(chat: LocalChatViewModel, tasks: [CompanionTaskRecord], cli: [AIWork]) -> [IslandWork] {
        var result: [IslandWork] = []
        if let id = chat.generatingID, let conversation = chat.conversations.first(where: { $0.id == id }) {
            let request = conversation.messages.last(where: { $0.role == .user })?.text ?? conversation.title
            // Pedido passado a um colega: quem aparece trabalhando é o colega.
            var persona = conversation.persona, gesture: WorkGesture? = chat.usesEngine ? chat.gesture : nil
            if case .teammate(let person)? = gesture { persona = person; gesture = .acting }
            result.append(IslandWork(id: "chat:" + id, persona: persona, detail: line(request),
                                     startedAt: chat.generationStartedAt, source: .chat(id), researching: gesture == .researching, gesture: gesture))
        }
        for task in tasks where task.state == .running {
            let steps = task.workflow ?? []
            let current = steps.first { $0.result == nil }
            let persona = current.map { $0.kind == .research ? .sig : $0.persona } ?? .sig
            result.append(IslandWork(id: "task:\(task.id)", persona: persona, detail: line(current?.request ?? task.request), startedAt: task.updatedAt,
                                     step: steps.isEmpty ? nil : steps.filter { $0.result != nil }.count, steps: steps.isEmpty ? nil : steps.count,
                                     source: .task(task.id), researching: current?.kind == .research || (steps.isEmpty && task.kind == .research)))
        }
        // CLIs de código são da Ada: ferramenta e projeto, lidos da atividade real.
        result += cli.map { IslandWork(id: "cli:" + $0.id, persona: .ada, detail: "\($0.provider.title) · \($0.project)", startedAt: $0.startedAt, source: .cli) }
        return onePerPerson(result)
    }
    /// Uma linha por pessoa. O terminal que o próprio app abriu para atender o pedido é o mesmo
    /// trabalho e some; outro trabalho de verdade entra na conta "e mais N".
    static func onePerPerson(_ works: [IslandWork]) -> [IslandWork] {
        works.reduce(into: []) { rows, work in
            guard let at = rows.firstIndex(where: { $0.persona == work.persona }) else { rows.append(work); return }
            if work.source == .cli, rows[at].source != .cli, let own = work.startedAt, let asked = rows[at].startedAt, own >= asked.addingTimeInterval(-2) { return }
            rows[at].more += 1
        }
    }
    static func line(_ text: String) -> String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.count > 60 ? String(first.prefix(59)) + "…" : first
    }
}

/// Medidas das formas. A altura é sempre a do conteúdo: nada de espaço reservado para enfeite.
enum IslandMetrics {
    static let eyes = Color(red: 0.949, green: 0.922, blue: 0.871)
    static let restWing: CGFloat = 42
    static let workingWidth: CGFloat = 330
    static let peekWidth: CGFloat = 420
    static let noticeWidth: CGFloat = 440
    static let panelWidth: CGFloat = 480
    static let listeningWidth: CGFloat = 480
    static let sideWidth: CGFloat = 360
    static let inset: CGFloat = 16
    /// Altura de uma página numa coluna só: a do conteúdo quando ele é curto, senão rola.
    static func columnHeight(_ page: NotchPresentation) -> CGFloat {
        switch page { case .aiLimits, .system, .audio, .calendar: 600; case .files, .capture, .clipboard, .agentRoom: 480; default: 0 }
    }
    static let row: CGFloat = 40
    static let maxRows = 4

    static func peek(_ snapshot: IslandSnapshot) -> CGFloat {
        let works = min(snapshot.works.count, 3)
        let bars = snapshot.works.prefix(3).filter { $0.progress != nil }.count
        var rows = CGFloat(works) * 36 + CGFloat(bars) * 9
        if !snapshot.approvals.isEmpty { rows += 36 }
        if snapshot.timer { rows += 36 }
        if snapshot.nudge { rows += 44 }
        // O personagem fica de pé ao lado das linhas e nunca é cortado.
        return max(10 + rows + 30, 104)
    }
    static func notice(_ snapshot: IslandSnapshot, form: IslandForm) -> CGFloat {
        guard form == .approval, let approval = snapshot.approvals.first else { return 92 }
        return approval.detail(false).count > 48 ? 142 : 126
    }
    static func panel(_ snapshot: IslandSnapshot, tab: IslandHomeTab, open: String? = nil, quick: Bool, tabs: Bool = false) -> CGFloat {
        // A linha das abas só existe com mais de uma aba.
        let chrome: CGFloat = 14 + (tabs || !snapshot.approvals.isEmpty || tab == .chat ? 40 : 0) + 40 + 12 + 18 + (quick && tab == .now ? 46 : 0)
        switch tab {
        case .now, .chat: return chrome + now(snapshot)
        case .approvals: return chrome + approvals(snapshot, open: open)
        }
    }
    /// O cartão inteiro do pedido aberto e, com mais de um, a linha "mais N".
    static func approvals(_ snapshot: IslandSnapshot, open: String? = nil) -> CGFloat {
        let card: CGFloat = switch snapshot.approvals.first(where: { $0.id == open }) ?? snapshot.approvals.first {
        case .engine(let request): EnginePermissionCard.stage + (request.detail == nil ? 214 + CGFloat(min(3, request.summary.count / 62)) * 17 : 344) + (EnginePermissionCard.why(request, english: false).map { 30 + CGFloat($0.count / 48) * 17 } ?? 0)
        case .system: 150
        case nil: 0
        }
        return card + (snapshot.approvals.count > 1 ? 8 + row : 0)
    }
    static func now(_ snapshot: IslandSnapshot) -> CGFloat {
        var rows = CGFloat(min(maxRows, snapshot.supporting.count)) * row
        if snapshot.nudge { rows += 52 }
        if snapshot.timerSupports { rows += row }
        if snapshot.awake { rows += row }
        if snapshot.nextEvent != nil { rows += row }
        return IslandStage.height + (rows > 0 ? rows + 8 : 0)
    }
}

/// Os seis pontos em que a bolha gruda.
enum BubbleSpot: String, CaseIterable, Sendable {
    case topLeft, left, bottomLeft, topRight, right, bottomRight
    static let size: CGFloat = 54
    static let margin: CGFloat = 18
    func origin(in area: CGRect) -> CGPoint {
        let left = area.minX + Self.margin, right = area.maxX - Self.margin - Self.size
        let bottom = area.minY + Self.margin, top = area.maxY - Self.margin - Self.size
        return switch self {
        case .topLeft: CGPoint(x: left, y: top)
        case .left: CGPoint(x: left, y: (top + bottom) / 2)
        case .bottomLeft: CGPoint(x: left, y: bottom)
        case .topRight: CGPoint(x: right, y: top)
        case .right: CGPoint(x: right, y: (top + bottom) / 2)
        case .bottomRight: CGPoint(x: right, y: bottom)
        }
    }
    static func nearest(to origin: CGPoint, in area: CGRect) -> BubbleSpot {
        allCases.min { a, b in
            let p = a.origin(in: area), q = b.origin(in: area)
            return hypot(p.x - origin.x, p.y - origin.y) < hypot(q.x - origin.x, q.y - origin.y)
        } ?? .bottomRight
    }
}

/// Onde o painel nasce quando o companheiro não está no notch.
enum FloatingPlacement {
    static func frame(size: CGSize, placement: CompanionPlacement, area: CGRect, anchor: CGRect) -> CGRect {
        let gap: CGFloat = 10
        var origin: CGPoint
        switch placement {
        case .side:
            origin = CGPoint(x: area.maxX - size.width - 8, y: area.midY - size.height / 2)
        case .menuBar, .notch:
            origin = CGPoint(x: area.maxX - size.width - 12, y: area.maxY - size.height - 6)
        case .bubble:
            let x = anchor.midX > area.midX ? anchor.maxX - size.width : anchor.minX
            origin = CGPoint(x: x, y: anchor.midY > area.midY ? anchor.minY - gap - size.height : anchor.maxY + gap)
        case .cursor:
            origin = CGPoint(x: anchor.maxX + gap, y: anchor.minY - gap - size.height)
            if origin.x + size.width > area.maxX - 8 { origin.x = anchor.minX - gap - size.width }
            if origin.y < area.minY + 8 { origin.y = anchor.maxY + gap }
        }
        origin.x = min(max(origin.x, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8))
        origin.y = min(max(origin.y, area.minY + 8), max(area.minY + 8, area.maxY - size.height - 6))
        return CGRect(origin: origin, size: size)
    }
    /// Altura que uma página tem sem o painel sair do lugar. Pouco demais, ela sobe só o que falta.
    static func room(under top: CGPoint, area: CGRect) -> CGFloat { max(360, top.y - area.minY - 8) }
    /// O painel já aberto muda de página e continua com o mesmo canto de cima.
    static func held(top: CGPoint, size: CGSize, area: CGRect) -> CGRect {
        CGRect(x: min(max(top.x, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8)),
               y: min(max(top.y - size.height, area.minY + 8), max(area.minY + 8, area.maxY - size.height - 6)), width: size.width, height: size.height)
    }
}
