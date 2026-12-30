import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview", calendar = "Calendar", focus = "Timers", activation = "Activation", appearance = "Appearance", dynamicIsland = "Dynamic Island", aiLimits = "AI agents", audio = "Audio", clipboard = "Clipboard", system = "System", keepAwake = "Keep awake", displayPower = "Display & power"
    var id: String { rawValue }
    case desktop = "Windows", files = "Files", capture = "Capture", agentRoom = "Ada’s room", team = "Team", settings = "Settings", projects = "Projects", vault = "Vault"
    // Each teammate's own board, opened from their group in the sidebar.
    case chompBoard = "Chomp's board", ritaBoard = "Rita's board", adaBoard = "Ada's board", ganttBoard = "Gantt's board", elinorBoard = "Elinor's board", toniBoard = "Toni's board"
    static func board(_ persona: LocalChatPersona) -> Self {
        switch persona { case .sig: .chompBoard; case .rita: .ritaBoard; case .ada: .adaBoard; case .gantt: .ganttBoard; case .elinor: .elinorBoard; case .toni: .toniBoard }
    }
    var boardPersona: LocalChatPersona? {
        switch self { case .chompBoard: .sig; case .ritaBoard: .rita; case .adaBoard: .ada; case .ganttBoard: .gantt; case .elinorBoard: .elinor; case .toniBoard: .toni; default: nil }
    }
    /// The sidebar, grouped by who looks after each page.
    static let teamGroups: [(LocalChatPersona, [Self])] = [
        (.sig, [.desktop, .displayPower, .keepAwake, .capture, .audio, .system, .settings]),
        (.rita, [.focus]),
        (.gantt, [.calendar, .files, .clipboard]),
        (.ada, [.aiLimits]),
        (.elinor, []),
        (.toni, []),
    ]
    func title(english: Bool) -> String {
        if let person = boardPersona { return person.title }
        if english { return self == .overview ? "Today" : self == .focus ? "Timers and Keep Awake" : self == .agentRoom ? "Conversations" : self == .files ? "Library" : rawValue }
        switch self {
        case .overview: return "Hoje"
        case .team: return "Equipe"
        case .projects: return "Projetos"
        case .settings: return "Ajustes"
        case .vault: return "Cofre"
        case .agentRoom: return "Conversas"
        case .calendar: return "Agenda"
        case .focus: return "Timers e Keep Awake"
        case .activation: return "Ativação"
        case .appearance: return "Aparência"
        case .dynamicIsland: return "Widget"
        case .aiLimits: return "Uso de IA"
        case .audio: return "Áudio"
        case .clipboard: return "Área de transferência"
        case .system: return "Sistema"
        case .keepAwake: return "Keep Awake"
        case .displayPower: return "Tela e energia"
        case .desktop: return "Janelas"
        case .files: return "Biblioteca"
        case .capture: return "Captura"
        default: return rawValue
        }
    }
    /// The four places that always stay in the sidebar (⌘1 to ⌘4).
    static let places: [Self] = [.overview, .agentRoom, .team, .files]
    /// O menu "Ferramentas": só o que o dono do app escolheu manter (24/12/2026).
    static let tools: [Self] = [.aiLimits, .calendar, .focus, .system, .audio] + (ParkedFeatures.visible ? parked : [])
    /// Guardadas: as páginas continuam no código, fora do menu e da busca.
    static let parked: [Self] = [.desktop, .displayPower, .files, .capture, .clipboard]
    static var reachable: [Self] { allCases.filter { ParkedFeatures.visible || !parked.contains($0) } }
    func subtitle(english: Bool) -> String {
        if let person = boardPersona { return CompanionTeamCopy.long(person, en: english) }
        return switch self {
        case .overview: english ? "What happened and what needs you." : "O que aconteceu e o que precisa de você."
        case .team: english ? "Chomp and the specialists, and what each one can notice." : "O Chomp e os especialistas, e o que cada um pode notar."
        case .settings: english ? "How to call Chomp, how it looks and where the widget sits." : "Como chamar o Chomp, a aparência e onde fica o widget."
        case .agentRoom: english ? "Start with Chomp. Bring a specialist into the conversation when you need one." : "Comece com o Chomp e conte com um especialista quando precisar."
        case .calendar: english ? "A clear view of your commitments and reminders." : "Seus compromissos e lembretes, em uma visão clara."
        case .focus: english ? "Your pace, and your Mac awake for as long as you need." : "Seu ritmo, e o Mac acordado pelo tempo que você precisar."
        case .files: english ? "Keep useful documents and finished work within reach." : "Seus documentos e resultados úteis, sempre por perto."
        case .capture: english ? "Save a moment, highlight a detail, read what's on screen." : "Guarde uma imagem, destaque um detalhe e leia o que está na tela."
        case .clipboard: english ? "Find and reuse what you've copied on this Mac." : "Encontre e reutilize o que você copiou neste Mac."
        case .activation: english ? "Choose how to call Chomp, speak and interact." : "Escolha como chamar o Chomp, falar e interagir."
        case .appearance: english ? "A space that fits your day, with your companions close by." : "Um espaço com a sua cara e seus companheiros por perto."
        case .dynamicIsland: english ? "Arrange your floating companion and quick controls." : "Organize seu companheiro flutuante e os controles rápidos."
        case .audio: english ? "Your sound devices and app volume, in one place." : "Dispositivos de som e volume dos apps, no mesmo lugar."
        case .aiLimits: english ? "Understand your usage, limits and recent activity." : "Acompanhe seu uso, os limites e a atividade recente."
        case .system: english ? "A clear view of how your Mac is doing." : "Uma visão clara de como o seu Mac está funcionando."
        case .keepAwake: english ? "Keep your Mac awake for as long as you need." : "Mantenha seu Mac acordado pelo tempo que você precisar."
        case .displayPower: english ? "Make your screen and power settings comfortable." : "Ajuste a tela e a energia para o seu dia."
        case .desktop: english ? "Make room for your work. Arrange windows and spaces." : "Dê espaço ao seu trabalho. Organize janelas e áreas de trabalho."
        default: ""
        }
    }
    /// The team member who looks after this tool (shown in the tool's page header).
    var owner: LocalChatPersona? {
        switch self {
        case .focus: .rita
        case .clipboard, .files: .gantt
        // Mac utilities belong to Chomp, the orchestrator; Elinor is finances only.
        case .desktop, .displayPower, .keepAwake, .system, .capture, .audio: .sig
        case .aiLimits: .ada
        case .calendar: .gantt
        case .settings: .sig
        case .overview, .team, .projects, .vault, .agentRoom, .activation, .appearance, .dynamicIsland: nil
        default: boardPersona
        }
    }
    var symbol: String {
        switch self {
        case .desktop: "macwindow.on.rectangle"
        case .overview: "sun.max"
        case .team: "person.2"
        case .projects: "briefcase"
        case .vault: "lock"
        case .settings: "gearshape"
        case .calendar: "calendar"
        case .focus: "timer"
        case .activation: "keyboard"
        case .appearance: "slider.horizontal.3"
        case .dynamicIsland: "rectangle.topthird.inset.filled"
        case .aiLimits: "chart.bar.xaxis"
        case .agentRoom: "bubble.left.and.bubble.right"
        case .audio: "speaker.wave.2"
        case .system: "cpu"
        case .keepAwake: "cup.and.saucer"
        case .displayPower: "sun.max"
        case .clipboard: "doc.on.clipboard"
        case .files: "tray"
        case .capture: "viewfinder"
        default: "square.grid.2x2"
        }
    }
}

@MainActor
final class WorkspaceViewModel: ObservableObject {
    @Published var section: AppSection
    init(section: AppSection = .overview) { self.section = section }
}

extension Notification.Name {
    /// Posted by ⌘, so the main window shows Ferramentas > Ajustes.
    static let openWorkspaceChats = Notification.Name("HeyChomp.openWorkspaceChats")
    static let openWorkspaceSettings = Notification.Name("HeyChomp.openWorkspaceSettings")
}
