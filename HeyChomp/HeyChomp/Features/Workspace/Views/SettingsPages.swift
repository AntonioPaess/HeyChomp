import SwiftUI

/// Geral: quem você é, seus dados, o Mac e a aparência, em duas linhas de dois cartões.
struct GeneralSettingsPage: View {
    @ObservedObject private var lesson = LessonPlayer.shared
    @ObservedObject var notch: NotchWidgetViewModel
    let en: Bool
    @EnvironmentObject private var preferences: CompanionPreferences
    @AppStorage(DisplayUnits.currencyKey) private var currency = DisplayUnits().currency
    @AppStorage(DisplayUnits.measureKey) private var measure = DisplayUnits().measure
    @Environment(\.pageHeight) private var pageHeight
    var body: some View {
        let room = PageGrid.body(pageHeight, below: 50) - PageGrid.gap
        VStack(spacing: PageGrid.gap) {
            AccountSettingsView(en: en, height: room * 0.44)
            PageRow(height: room * 0.56) {
                PageCard(title: en ? "On your Mac" : "No seu Mac", spacing: 8) { VStack(spacing: 0) {
                    PageToggle(title: en ? "Open on the screen with the pointer" : "Abrir na tela onde está o cursor", isOn: Binding(get: { notch.followsPointerScreen }, set: { notch.followsPointerScreen = $0 })).pageLine(first: true)
                    PageToggle(title: en ? "Chomp beside the pointer" : "Chomp ao lado do cursor", isOn: $preferences.cursorCompanion).pageLine()
                    PhoneLinkSetting(en: en).pageLine()
                    PageSetting(title: en ? "Language" : "Idioma") {
                        Picker(en ? "Language" : "Idioma", selection: $preferences.language) { ForEach(CompanionIntroductionLanguage.allCases) { Text(verbatim: $0.name).tag($0) } }.labelsHidden().frame(width: 160)
                    }.pageLine()
                    PageSetting(title: en ? "Currency and units" : "Moeda e medidas") {
                        HStack(spacing: 8) {
                            Picker(en ? "Currency" : "Moeda", selection: $currency) { ForEach(DisplayCurrency.allCases) { Text(verbatim: $0.title(en)).tag($0) } }.labelsHidden().frame(width: 118)
                                .onChange(of: currency) { Task { await ProjectsViewModel.shared.refreshUsage() } }
                            Picker(en ? "Units" : "Medidas", selection: $measure) { ForEach(DisplayMeasure.allCases) { Text(verbatim: $0.title(en)).tag($0) } }.labelsHidden().frame(width: 118)
                        }
                    }.pageLine()
                    PageSetting(title: en ? "Introduction" : "Apresentação") {
                        HStack(spacing: 8) {
                                                        Button(lesson.isPreparing ? (en ? "Wait…" : "Já vai…") : (en ? "Lesson" : "Aula")) { LessonPlayer.shared.play(.blackHole, english: preferences.language == .english, calm: !preferences.characterMotion || preferences.usesReducedMotion, voice: preferences.speechConfiguration) }.buttonStyle(IslandActionStyle(height: 28)).disabled(lesson.isPreparing).fixedSize()
                            Button(en ? "Review" : "Rever") { preferences.onboardingComplete = false }.buttonStyle(IslandActionStyle(height: 28)).fixedSize()
                        }
                    }.pageLine()
                } }
                AppearanceSettingsPage(en: en)
            }
        }
    }
}

struct VoiceSettingsPage: View {
    @ObservedObject var activation: ActivationController
    let en: Bool
    var body: some View {
        VStack(spacing: PageGrid.gap) {
            PageRow {
                PageCard(title: en ? "Chomp's voice" : "Voz do Chomp") { CompanionVoiceSettings() }
                PageCard(title: en ? "Talk to Chomp" : "Falar com o Chomp") { talking }
            }
            PageCard(title: en ? "Shortcuts" : "Atalhos") { shortcuts }
        }
    }
    @ViewBuilder private var talking: some View {
        PageSetting(title: en ? "One request" : "Um pedido", detail: en ? "“Open Safari”, “search for recipes” or any question." : "“Abre o Safari”, “pesquise receitas” ou uma pergunta.") {
            Button(activation.isVoiceBusy ? (en ? "Cancel" : "Cancelar") : (en ? "Speak" : "Falar")) { if activation.isVoiceBusy { activation.cancelVoiceCommand() } else { activation.toggleListening() } }.buttonStyle(IslandActionStyle())
        }
        CallShortcutSetting(shortcut: activation.voiceShortcut?.label ?? "", en: en)
        PageSetting(title: en ? "Conversation" : "Conversa", detail: en ? "The microphone stays on until you stop. You can interrupt him." : "O microfone fica ligado até você parar. Dá para interromper.") {
            Button(activation.isConversing ? (en ? "Stop" : "Parar") : (en ? "Start" : "Iniciar")) { activation.toggleConversation() }.buttonStyle(IslandActionStyle(primary: activation.isConversing))
        }
        Spacer(minLength: 0)
        // Sem conversa aberta, "Conversa encerrada" não informa nada.
        ForEach([activation.isConversing ? activation.conversation.status : "", activation.voiceStatus].filter { !$0.isEmpty }, id: \.self) { note($0) }
        if !activation.transcript.isEmpty { Text(verbatim: "“\(activation.transcript)”").fixedSize(horizontal: false, vertical: true) }
        if let settings = activation.voicePermissionSettingsURL { Button(en ? "Open voice permission" : "Abrir permissão de voz") { NSWorkspace.shared.open(settings) }.buttonStyle(IslandActionStyle()) }
    }
    @ViewBuilder private var shortcuts: some View {
        shortcut(en ? "Show Chomp" : "Mostrar o Chomp", en ? "From any app." : "De qualquer app.", .companion, activation.shortcutStatus)
        shortcut(en ? "Talk to Chomp" : "Falar com o Chomp", en ? "Calls him, and hangs up. Without ChatGPT, hold to speak." : "Liga para ele, e desliga. Sem o ChatGPT, segure para falar.", .voice, activation.voiceShortcutStatus)
        if ParkedFeatures.visible || activation.shortcut(for: .clipboard) != nil { shortcut(en ? "Clipboard" : "Área de transferência", "", .clipboard, activation.clipboardShortcutStatus) }
        if activation.voiceShortcut?.isModifierOnly == true {
            PageSetting(title: en ? "A shortcut with a letter works in every app without keyboard access." : "Um atalho com letra funciona em todos os apps sem acesso ao teclado.") {
                Button("Control + Option + V") { activation.setShortcut(.voice, for: .voice) }.buttonStyle(IslandActionStyle())
            }
        }
        if activation.recordingShortcut != nil { note("Press your combination. Release modifier-only keys to save. Escape cancels.") }
        HStack(spacing: 10) {
            if let date = activation.lastShortcutActivation { Text(verbatim: (en ? "Last used at " : "Último uso às ") + date.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
            Spacer(minLength: 0)
            if activation.needsShortcutPermission { Button("Allow modifier shortcuts in other apps") { activation.enableModifierShortcuts() }.buttonStyle(IslandActionStyle()) }
            Button("Restore shortcuts") { activation.recoverShortcuts() }.buttonStyle(IslandActionStyle())
        }
    }
    private func shortcut(_ title: String, _ detail: String, _ action: ShortcutAction, _ status: String) -> some View {
        PageSetting(title: title, detail: [detail, Self.words(status)].filter { !$0.isEmpty }.joined(separator: " ")) { ShortcutRecorder(action: action) }
    }
    /// "⌃⌥S · Ready" chega em partes: o atalho já aparece no botão e só a frase é traduzida.
    static func words(_ status: String) -> String { NSLocalizedString(status.components(separatedBy: " · ").last ?? status, comment: "") }
    private func note(_ text: String) -> some View { Text(LocalizedStringKey(text)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true) }
}

struct AppearanceSettingsPage: View {
    let en: Bool
    @EnvironmentObject private var preferences: CompanionPreferences
    var body: some View {
        // Uma chave só: quem já tinha parado só os personagens continua com ela ligada.
        let still = Binding(get: { preferences.reduceMotion || !preferences.characterMotion }, set: { preferences.reduceMotion = $0; preferences.characterMotion = !$0 })
        PageCard(title: en ? "Appearance" : "Aparência", spacing: 8) { VStack(spacing: 0) {
            PageSetting(title: en ? "Light or dark" : "Claro ou escuro") {
                Picker(en ? "Light or dark" : "Claro ou escuro", selection: $preferences.appearance) { ForEach(AppAppearance.allCases) { Text(verbatim: $0.title(en)).tag($0) } }.labelsHidden().frame(width: 160)
            }.pageLine(first: true)
            PageToggle(title: en ? "Reduce motion" : "Reduzir movimento", detail: en ? "Still characters, screens without animation" : "Personagens parados e telas sem animação", isOn: still).pageLine()
            PageToggle(title: en ? "Compact active timer" : "Timer ativo compacto", isOn: $preferences.compactTimer).pageLine()
            PageToggle(title: en ? "Glass in windows and panels" : "Vidro nas janelas e nos painéis", isOn: $preferences.windowGlass).pageLine()
            PageToggle(title: en ? "Glass in the open widget" : "Vidro no widget aberto", isOn: $preferences.islandGlass).pageLine()
        } }
    }
}

struct AlertsSettingsPage: View {
    @ObservedObject var nudges: RitaStandNudges
    @ObservedObject var events: CompanionEventCenter
    @ObservedObject var calendar: CalendarViewModel
    let en: Bool
    let animates: Bool
    @Environment(\.pageHeight) private var pageHeight
    var body: some View {
        let room = PageGrid.body(pageHeight, below: 50) - PageGrid.gap
        VStack(spacing: PageGrid.gap) { row(room * 0.54); quiet.frame(minHeight: room * 0.46) }
    }
    private var asleep: Set<Int> {
        let start = calendar.quietStart, end = calendar.quietEnd
        return Set((0..<24).filter { start == end ? false : start < end ? $0 >= start && $0 < end : $0 >= start || $0 < end })
    }
    /// O mesmo horário da Agenda: vale para lembretes, compromissos e avisos de tarefas.
    private var quiet: some View {
        PageCard(title: en ? "Quiet hours" : "Horário de silêncio") {
            HStack(spacing: 10) {
                Text(en ? "From" : "Das"); hour(en ? "From" : "Das", $calendar.quietStart)
                Text(en ? "until" : "até as"); hour(en ? "Until" : "Até as", $calendar.quietEnd)
                Spacer(minLength: 0)
            }
            // O dia inteiro numa fita: aceso é quando ninguém avisa.
            VStack(spacing: 8) {
                HStack(spacing: 3) { ForEach(0..<24, id: \.self) { at in RoundedRectangle(cornerRadius: 4).fill(CompanionStyle.edge.opacity(asleep.contains(at) ? 0.85 : 0.10)) } }.frame(minHeight: 32, maxHeight: 64)
                HStack { ForEach([0, 6, 12, 18], id: \.self) { Text(verbatim: "\($0)h").frame(maxWidth: .infinity, alignment: .leading) } }.font(.system(size: 11)).monospacedDigit().foregroundStyle(CompanionStyle.muted)
            }.frame(maxHeight: .infinity).accessibilityHidden(true)
            Text(verbatim: calendar.quietStart == calendar.quietEnd ? (en ? "Same hour on both: alerts at any time." : "Mesma hora nos dois: avisos a qualquer momento.") : (en ? "Reminders wait until the end of the silence." : "Os lembretes esperam o fim do silêncio.")).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
        }
    }
    private func hour(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) { ForEach(0..<24, id: \.self) { Text(verbatim: String(format: "%02d:00", $0)).tag($0) } }.labelsHidden().frame(width: 100)
    }
    private func row(_ height: CGFloat) -> some View {
        PageRow(height: height) {
            VStack(alignment: .leading, spacing: 14) {
                HStack { PageTitle(en ? "Time to stand up" : "Hora de levantar"); Spacer(); Toggle(en ? "Time to stand up" : "Hora de levantar", isOn: $nudges.enabled).labelsHidden().toggleStyle(WorkspaceSwitchStyle()) }
                HStack(spacing: 16) {
                    IslandActor(persona: .rita, animation: .idle, size: 104, animates: animates)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "\(nudges.thresholdMinutes) min").font(.system(size: 38, weight: .thin)).monospacedDigit()
                        Text(en ? "without leaving the Mac" : "sem sair do Mac").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted)
                    }
                    Spacer(minLength: 0)
                    Stepper(en ? "Remind after" : "Avisar depois de", value: $nudges.thresholdMinutes, in: 20...120, step: 5).labelsHidden().disabled(!nudges.enabled)
                }.opacity(nudges.enabled ? 1 : 0.5).frame(maxHeight: .infinity)
                Text(en ? "Rita only reads how long since your last key or click. A 5-minute pause counts as a break, and so does walking with your iPhone linked." : "A Rita só lê há quanto tempo foi a última tecla ou clique. Uma pausa de 5 minutos conta como intervalo, e andar também, com o iPhone ligado.").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).dashCard()
            PageCard(title: en ? "Task notifications" : "Avisos de tarefas", spacing: 8) {
                VStack(spacing: 0) { ForEach([(CompanionNotificationModule.calendar, en ? "Calendar" : "Agenda"), (.files, en ? "Files" : "Arquivos"), (.downloads, "Downloads")], id: \.0) { module, name in
                    PageToggle(title: name, isOn: Binding(get: { events.notificationsEnabled(module) }, set: { events.setNotifications($0, for: module) })).pageLine(first: module == .calendar)
                } }
                HStack(spacing: 12) {
                    Text(LocalizedStringKey(events.status)).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Allow notifications") { events.requestNotificationAccess() }.buttonStyle(IslandActionStyle()).fixedSize()
                }
            }
        }
    }
}

/// O atalho de voz abre a chamada do ChatGPT, quando ela existe neste Mac.
private struct CallShortcutSetting: View {
    let shortcut: String
    let en: Bool
    @ObservedObject private var call = LiveCall.shared
    @AppStorage(LiveCall.shortcutKey) private var off = false
    @AppStorage(LiveCall.understoodKey) private var understood = false
    var body: some View {
        PageSetting(title: en ? "Live call on the shortcut" : "Chamada ao vivo no atalho", detail: detail) {
            Toggle("", isOn: Binding(get: { call.isReady && understood && !off }, set: { off = !$0; if $0 { understood = true } })).labelsHidden().toggleStyle(.checkbox).disabled(!call.isReady)
                .accessibilityLabel(en ? "Live call on the shortcut" : "Chamada ao vivo no atalho")
        }.task { await call.check() }
    }
    private var detail: String {
        if !call.isReady { return en ? "Needs your ChatGPT login in Codex. Until then the shortcut uses this Mac's voice." : "Precisa do seu login do ChatGPT no Codex. Até lá o atalho usa a voz deste Mac." }
        return en ? "\(shortcut) calls Chomp and hangs up. Your voice and the spoken answers go through ChatGPT, on your plan." : "\(shortcut) liga para o Chomp e desliga. Sua voz e as respostas faladas passam pelo ChatGPT, no seu plano."
    }
}
