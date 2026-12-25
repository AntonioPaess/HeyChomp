import AVFoundation
import Speech
import SwiftUI
import UserNotifications

/// As liberações do macOS que a apresentação oferece. Nenhuma é obrigatória.
enum MacAccess: String, CaseIterable, Identifiable, Sendable {
    case screen, control, voice, notices
    var id: String { rawValue }
    var symbol: String { switch self { case .screen: "viewfinder"; case .control: "cursorarrow.click.2"; case .voice: "mic"; case .notices: "bell" } }
    func title(_ en: Bool) -> String {
        switch self {
        case .screen: en ? "See the screen" : "Ver a tela"
        case .control: en ? "Accessibility" : "Acessibilidade"
        case .voice: en ? "Microphone and speech" : "Microfone e fala"
        case .notices: en ? "Notifications" : "Notificações"
        }
    }
    func reason(_ en: Bool) -> String {
        switch self {
        case .screen: en ? "so Chomp understands what you are looking at, when you ask" : "para o Chomp entender o que você está vendo, quando você pedir"
        case .control: en ? "for shortcuts in any app, and to click and type for you" : "para o atalho valer em qualquer app, e para clicar e digitar por você"
        case .voice: en ? "to talk instead of typing; it listens only while you hold the shortcut" : "para falar em vez de escrever; só ouve quando você chama"
        case .notices: en ? "to tell you when something is done or needs you" : "para avisar quando algo terminar ou precisar de você"
        }
    }
    /// O nome da lista em Ajustes do Sistema.
    func list(_ en: Bool) -> String { self == .screen ? (en ? "Screen & System Audio Recording" : "Gravação de Tela e Áudio do Sistema") : title(en) }
    /// Estas só valem quando a pessoa liga a chave em Ajustes do Sistema.
    var needsSettings: Bool { self == .screen || self == .control }
    var settings: URL {
        let pane = switch self {
        case .screen: "com.apple.preference.security?Privacy_ScreenCapture"
        case .control: "com.apple.preference.security?Privacy_Accessibility"
        case .voice: "com.apple.preference.security?Privacy_Microphone"
        case .notices: "com.apple.Notifications-Settings.extension"
        }
        return URL(string: "x-apple.systempreferences:" + pane)!
    }
}

/// Consulta e pede as liberações. Consultar nunca abre pergunta do macOS.
@MainActor struct MacAccessService {
    var status: (MacAccess) async -> Bool
    var request: (MacAccess) async -> Void
    static func live(voice: @escaping () async -> Void) -> MacAccessService {
        MacAccessService { kind in
            switch kind {
            case .screen: return CGPreflightScreenCaptureAccess()
            case .control: return AXIsProcessTrusted()
            case .voice: return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && SFSpeechRecognizer.authorizationStatus() == .authorized
            case .notices: return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
            }
        } request: { kind in
            switch kind {
            case .screen: ScreenAccessRecovery.openSettings()
            case .control: NSWorkspace.shared.open(kind.settings)
            case .voice:
                let denied = AVCaptureDevice.authorizationStatus(for: .audio) == .denied || SFSpeechRecognizer.authorizationStatus() == .denied
                if denied { NSWorkspace.shared.open(kind.settings) } else { await voice() }
            case .notices:
                let center = UNUserNotificationCenter.current()
                if await center.notificationSettings().authorizationStatus == .denied { NSWorkspace.shared.open(kind.settings) }
                else { _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound]) }
            }
        }
    }
    static let none = MacAccessService(status: { _ in false }, request: { _ in })
}

struct OnboardingAccess: View {
    let service: MacAccessService
    let en: Bool
    @Binding var clipboard: Bool
    @State var guiding: MacAccess?
    @State private var granted: Set<MacAccess> = []
    @State private var asking: MacAccess?

    var body: some View {
        Group { if let guiding { guide(guiding) } else { list } }
            .task {
                // Percebe sozinho quando a chave é ligada em Ajustes do Sistema.
                while !Task.isCancelled {
                    var now: Set<MacAccess> = []
                    for kind in MacAccess.allCases where await service.status(kind) { now.insert(kind) }
                    if now != granted { granted = now }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }

    private var list: some View {
        VStack(spacing: 22) {
            OnboardingHeading(title: granted.count == MacAccess.allCases.count ? (en ? "All set. The team can get to work." : "Tudo certo. A equipe já pode trabalhar.") : (en ? "What I need you to allow" : "O que preciso que você libere"),
                              detail: en ? "Each one does only what is written. You can skip now and allow later." : "Cada uma só serve para o que está escrito. Dá para pular e liberar depois.")
            VStack(spacing: 8) {
                ForEach(MacAccess.allCases) { kind in
                    row(kind.symbol, kind.title(en), kind.reason(en)) {
                        if granted.contains(kind) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(CompanionStyle.accent).accessibilityLabel(en ? "Allowed" : "Liberado")
                        } else if asking == kind { ProgressView().controlSize(.small) }
                        else {
                            Button(en ? "Allow" : "Liberar") {
                                if kind.needsSettings { guiding = kind }
                                asking = kind
                                Task { await service.request(kind); asking = nil }
                            }.buttonStyle(IslandActionStyle(primary: true, height: 32)).accessibilityLabel((en ? "Allow: " : "Liberar: ") + kind.title(en))
                        }
                    }
                }
                row("doc.on.clipboard", en ? "Clipboard history" : "Histórico do que você copia", en ? "stays on this Mac; password managers are skipped" : "fica neste Mac; gerenciadores de senha ficam de fora") {
                    Toggle(en ? "Clipboard history" : "Histórico do que você copia", isOn: $clipboard).labelsHidden().toggleStyle(WorkspaceSwitchStyle())
                }
            }
        }
    }

    private func row<Trailing: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 36, height: 36).background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 14.5))
                Text(verbatim: detail).font(.system(size: 12.5)).foregroundStyle(CompanionStyle.muted)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 14).frame(minHeight: 60).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func guide(_ kind: MacAccess) -> some View {
        let done = granted.contains(kind)
        return HStack(alignment: .center, spacing: 40) {
            VStack(spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)).resizable().frame(width: 104, height: 104)
                    .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
                    .accessibilityLabel(en ? "HeyChomp icon, drag it to the list" : "Ícone do HeyChomp, arraste para a lista")
                Text(en ? "drag me to the list" : "me arraste para a lista").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            }
            .frame(width: 220, height: 220)
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(done ? CompanionStyle.accent : Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: done ? [] : [7, 6])) }
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: done ? (en ? "Allowed! I noticed by myself." : "Liberado! Percebi sozinho.") : kind.title(en)).font(.system(size: 26, weight: .light))
                if !done {
                    line(1, en ? "I opened System Settings in “\(kind.list(en))”" : "Abri os Ajustes do Sistema em “\(kind.list(en))”")
                    line(2, en ? "If HeyChomp is not there, drag the icon to the list" : "Se o HeyChomp não estiver lá, arraste o ícone para a lista")
                    line(3, en ? "Turn the switch on and come back" : "Ligue a chave e volte")
                    if kind == .screen {
                        Text(en ? "macOS may ask to quit and reopen. That's fine: I come back to this step." : "O macOS pode pedir para fechar e reabrir. Tudo bem: eu volto neste passo.")
                            .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(en ? "Waiting for you to turn it on…" : "Esperando você ligar…").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
                }
                HStack(spacing: 10) {
                    Button(done ? "OK" : (en ? "Back to the list" : "Voltar à lista")) { guiding = nil }.buttonStyle(IslandActionStyle(primary: done, height: 34))
                    if !done { Button(en ? "Open Settings again" : "Abrir Ajustes de novo") { NSWorkspace.shared.open(kind.settings) }.buttonStyle(IslandActionStyle(height: 34)) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func line(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)").font(.system(size: 12, weight: .medium)).frame(width: 22, height: 22).background(Color.white.opacity(0.1), in: Circle())
            Text(verbatim: text).font(.system(size: 14)).foregroundStyle(CompanionStyle.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
        }
    }
}

struct OnboardingHeading: View {
    let title: String
    var detail: String?
    var body: some View {
        VStack(spacing: 8) {
            Text(verbatim: title).font(.system(size: 30, weight: .light)).accessibilityAddTraits(.isHeader)
            if let detail { Text(verbatim: detail).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted) }
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}
