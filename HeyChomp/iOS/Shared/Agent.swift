import SwiftUI

/// Os seis personagens da equipe HeyChomp. O Chomp coordena; os outros são especialistas.
/// Compilado pelo iPhone, pelo Watch e pelos widgets.
enum Agent: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case chomp, rita, ada, gantt, elinor, toni

    var id: String { rawValue }

    var name: String {
        switch self {
        case .chomp: "Chomp"
        case .rita: "Rita"
        case .ada: "Ada"
        case .gantt: "Gantt"
        case .elinor: "Elinor"
        case .toni: "Toni"
        }
    }

    /// Papel em poucas palavras (listas e cartões).
    var role: String {
        switch self {
        case .chomp: tr("coordena a equipe", "runs the team")
        case .rita: tr("foco e saúde", "focus and health")
        case .ada: tr("código e IA", "code and AI")
        case .gantt: tr("agenda e diário", "calendar and journal")
        case .elinor: tr("finanças", "finances")
        case .toni: tr("assistente pessoal", "personal assistant")
        }
    }

    /// Linha embaixo do nome, na tela do agente.
    var tagline: String {
        switch self {
        case .chomp: tr("Recebe o pedido e passa para quem entende", "Takes your request to whoever knows best")
        case .rita: tr("Seu foco e seu corpo", "Your focus and your body")
        case .ada: tr("Código, PRs e modelos de IA", "Code, PRs and AI models")
        case .gantt: tr("Seu dia e seu diário", "Your day and your journal")
        case .elinor: tr("Quanto dá para gastar, sem susto", "What you can spend, no surprises")
        case .toni: tr("Ligações, mensagens e lugares", "Calls, messages and places")
        }
    }

    /// "Pergunte ao Chomp", "Pergunte à Rita".
    var askPrompt: String {
        switch self {
        case .chomp, .gantt, .toni: tr("Pergunte ao \(name)", "Ask \(name)")
        case .rita, .ada, .elinor: tr("Pergunte à \(name)", "Ask \(name)")
        }
    }

    /// Cor de marca: anéis, pontos e barras. Só vai em texto no nome de quem fala num grupo.
    var tint: Color {
        switch self {
        case .chomp: Color(hex: 0x3EDC9A)
        case .rita: Color(hex: 0xDB9CF6)
        case .ada: Color(hex: 0x1497A5)
        case .gantt: Color(hex: 0xF3E334)
        case .elinor: Color(hex: 0xCF7B03)
        case .toni: Color(hex: 0xA96EFC)
        }
    }

    /// Personagem inteiro, em vetor.
    var figure: String { "Agente-\(rawValue)" }
    /// Só o rosto, para tamanhos pequenos.
    var face: String { "Rosto-\(rawValue)" }

    /// Nome do ícone alternativo do app. `nil` é o ícone padrão, o Chomp.
    var alternateIconName: String? { self == .chomp ? nil : "AppIcon-\(name)" }
    var iconPreviewName: String { "IconPreview-\(rawValue)" }

    static var specialists: [Agent] { allCases.filter { $0 != .chomp } }
}

extension Color {
    /// Cor sRGB a partir de 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Uma cor para o escuro e outra para o claro. No relógio e nos widgets vale sempre a escura.
private func pair(_ dark: UInt32, _ light: UInt32, _ darkAlpha: Double = 1, _ lightAlpha: Double = 1) -> Color {
    #if os(watchOS)
    Color(hex: dark, opacity: darkAlpha)
    #else
    Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? UIColor(Color(hex: light, opacity: lightAlpha)) : UIColor(Color(hex: dark, opacity: darkAlpha)) })
    #endif
}

/// No escuro, preto com vidro; no claro, cinza de papel com cartões brancos. A menta só no que é ação ou positivo.
enum Palette {
    static let page = pair(0x000000, 0xF3F3F5)
    static let card = pair(0x141416, 0xFFFFFF)
    static let inset = pair(0x1D1D20, 0xEBEBEE)
    static let raised = pair(0x2A2A2D, 0xE2E2E6)
    /// Balões e o campo de escrever.
    static let bubble = pair(0x1F1F22, 0xFFFFFF)
    static let sheet = pair(0x1C1C1E, 0xF3F3F5)
    static let ink = pair(0xF5F5F7, 0x18181B)
    static let muted = pair(0x98989F, 0x65656E)
    static let accent = pair(0x3EDC9A, 0x0A7F54)
    static let onAccent = pair(0x04170F, 0xFFFFFF)
    /// O vidro dos cartões, o mesmo da Agenda e do Uso de IA no Mac: mais claro em cima, e o contorno também.
    static let glass = LinearGradient(colors: [pair(0xFFFFFF, 0xFFFFFF, 0.105, 1), pair(0xFFFFFF, 0xFFFFFF, 0.05, 0.88)], startPoint: .top, endPoint: .bottom)
    static let rim = LinearGradient(colors: [pair(0xFFFFFF, 0x000000, 0.22, 0.07), pair(0xFFFFFF, 0x000000, 0.05, 0.12)], startPoint: .top, endPoint: .bottom)
    static let hairline = pair(0xFFFFFF, 0x000000, 0.09, 0.09)
    static let track = pair(0xFFFFFF, 0x000000, 0.14, 0.10)
    static let warning = pair(0xFFB020, 0x9A5F00)
    static let destructive = pair(0xF26B6B, 0xC22F3A)
}

/// Rosto do agente num círculo escuro com o anel da cor dele.
struct AgentAvatar: View {
    let agent: Agent
    var size: CGFloat = 40
    var showsRing = true

    var body: some View {
        Image(size >= 44 ? agent.figure : agent.face)
            .resizable()
            .scaledToFit()
            .padding(size * 0.11)
            .frame(width: size, height: size)
            .background(Circle().fill(Color(hex: 0x111113)))
            .overlay { if showsRing { Circle().strokeBorder(agent.tint, lineWidth: max(1.5, size / 32)) } }
            .accessibilityHidden(true)
    }
}
