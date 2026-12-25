import SwiftUI

/// Keep Awake: o Chomp dorme quando o Mac pode dormir e abre o olho enquanto segura o Mac acordado.
struct KeepAwakeCard: View {
    @ObservedObject var controller: KeepAwakeViewModel
    let en: Bool
    let animates: Bool
    @State private var showsConditions = false
    @Environment(\.pageFit) private var fit
    private var number: String {
        if controller.enabled, let seconds = controller.remaining { return Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond)) }
        switch controller.request.mode {
        case .duration: let value = controller.request.minutes; return value < 60 ? "\(value) min" : "\(value / 60) h"
        case .until: return controller.request.until.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: en ? "en_US" : "pt_BR")))
        case .indefinite: return en ? "No limit" : "Sem limite"
        }
    }
    var body: some View {
        UtilityCard(title: "Keep Awake", note: controller.holding ? (en ? "holding" : "segurando") : controller.enabled ? (en ? "not holding" : "não está segurando") : nil, persona: .sig, animation: controller.holding ? .idle : .sleeping, animates: animates, number: number) {
            Button(controller.enabled ? (en ? "Stop" : "Parar") : (en ? "Turn on" : "Ligar")) { controller.enabled ? controller.stop() : controller.start() }.buttonStyle(IslandActionStyle(primary: !controller.enabled, height: 36))
        } controls: {
            Group {
                PageChoices(values: AwakeMode.allCases, selection: $controller.request.mode, columns: 3, height: 32) { mode in
                    switch mode { case .duration: en ? "Duration" : "Duração"; case .until: en ? "Until" : "Até"; case .indefinite: en ? "No limit" : "Sem limite" }
                }
                switch controller.request.mode {
                case .duration: PageChoices(values: [15, 30, 60, 120, 240, 480], selection: $controller.request.minutes, columns: 6, height: 32) { $0 < 60 ? "\($0) m" : "\($0 / 60) h" }
                case .until: DatePicker(en ? "Until" : "Até", selection: $controller.request.until, displayedComponents: [.date, .hourAndMinute]).frame(height: 32)
                case .indefinite: Text(en ? "Stays on until you stop it or quit HeyChomp." : "Fica ligado até você parar ou fechar o HeyChomp.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).frame(height: 32)
                }
                PageToggle(title: en ? "Keep the display on too" : "Manter a tela acesa também", isOn: $controller.request.keepDisplay)
            }.disabled(controller.enabled).opacity(controller.enabled ? 0.6 : 1)
            // Na gaveta o aviso ganha a linha inteira: cortado, ele não dizia o que falta.
            let stacks = fit.slim && !controller.missing.isEmpty
            (stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                Text(verbatim: summary).font(.system(size: 12)).foregroundStyle(controller.error == nil && controller.missing.isEmpty ? CompanionStyle.muted : .orange).fixedSize(horizontal: false, vertical: true)
                if !stacks { Spacer(minLength: 8) }
                if !controller.missing.isEmpty { Button(en ? "Hold anyway" : "Segurar assim mesmo") { controller.useAnywhere() }.buttonStyle(IslandActionStyle(primary: true, height: 28)).fixedSize() }
                else { Button(en ? "Conditions…" : "Condições…") { showsConditions.toggle() }.buttonStyle(IslandActionStyle(height: 28)).fixedSize()
                    .popover(isPresented: Binding(get: { showsConditions && !fit.widget }, set: { showsConditions = $0 }), arrowEdge: .bottom) { conditions.padding(18).frame(width: 360) } }
            }
            // No widget as condições abrem no próprio cartão: um balão sairia para fora do painel.
            if fit.widget && showsConditions { conditions }
        }
    }
    /// O erro primeiro; depois as condições que a pessoa ligou.
    private var summary: String {
        if let error = controller.error { return NSLocalizedString(error, comment: "") }
        if !controller.missing.isEmpty { return AwakeCondition.waiting(controller.missing, english: en) + (en ? ". Your Mac can still sleep." : ". O Mac ainda pode dormir.") }
        let request = controller.request
        let parts = [request.onlyOnAC ? (en ? "on power" : "na tomada") : nil, request.externalDisplayOnly ? (en ? "with a display" : "com monitor externo") : nil, request.applications.isEmpty ? nil : (en ? "with chosen apps" : "com os apps escolhidos")].compactMap { $0 }
        return parts.isEmpty ? (en ? "Works in any situation." : "Vale em qualquer situação.") : (en ? "Only " : "Só ") + parts.joined(separator: ", ") + "."
    }
    private var conditions: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageTitle(en ? "Conditions" : "Condições")
            Group {
                PageToggle(title: en ? "Only on power" : "Só ligado na tomada", isOn: $controller.request.onlyOnAC)
                PageToggle(title: en ? "Only with an external display" : "Só com um monitor externo", isOn: $controller.request.externalDisplayOnly)
                PageToggle(title: en ? "Resume when the app reopens" : "Continuar ao reabrir o app", isOn: $controller.request.restoreOnLaunch)
                PageSetting(title: en ? "Only while these apps run" : "Só enquanto estes apps rodam") { apps }
            }.disabled(controller.enabled)
            Text(en ? "Closing the lid still follows macOS rules: it needs power and an external display." : "Fechar a tampa segue as regras do macOS: precisa de tomada e de um monitor externo.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 13))
    }
    private var apps: some View {
        let chosen = controller.request.applications
        return Menu {
            Button(en ? "Any app" : "Qualquer app") { controller.request.applications = [] }
            Divider()
            ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }, id: \.processIdentifier) { app in
                let id = app.bundleIdentifier ?? ""
                Button { if chosen.contains(id) { controller.request.applications.removeAll { $0 == id } } else { controller.request.applications.append(id) } } label: { Label(app.localizedName ?? "App", systemImage: chosen.contains(id) ? "checkmark" : "app") }
            }
        } label: {
            HStack(spacing: 6) { Text(verbatim: chosen.isEmpty ? (en ? "Any app" : "Qualquer app") : "\(chosen.count)"); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)) }.foregroundStyle(CompanionStyle.ink)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}
