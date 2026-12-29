import SwiftUI

enum AwakeWords {
    static func short(_ power: MacPower) -> String {
        guard power.isOn() else { return tr("desligado", "off") }
        if !power.holding { return tr("esperando", "waiting") }
        return power.end.map { tr("até ", "until ") + hour($0) } ?? tr("ligado", "on")
    }
    static func hour(_ date: Date) -> String {
        let time = date.formatted(.dateTime.hour().minute().locale(AppLanguage.locale))
        return Calendar.current.isDateInToday(date) ? time : date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.locale)) + ", " + time
    }
    static func span(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" }
    static func waits(_ power: MacPower) -> String {
        let names = power.waits.map { $0 == "power" ? tr("a tomada", "the charger") : $0 == "display" ? tr("o monitor externo", "the external display") : tr("os apps escolhidos no Mac", "the apps chosen on the Mac") }
        return tr("Esperando ", "Waiting for ") + names.formatted(.list(type: .and).locale(AppLanguage.locale)) + tr(". Até lá, o Mac pode dormir.", ". Until then, your Mac can sleep.")
    }
}

/// O Keep Awake do Mac, visto e mudado daqui.
struct AwakeView: View {
    @Environment(AppModel.self) private var app
    @State private var plan = AwakePlan()
    private static let spans = [15, 30, 60, 120, 240, 480]

    var body: some View {
        ScreenScroll {
            if let power = app.macPower {
                TimelineView(.periodic(from: .now, by: 1)) { clock in state(power, clock.date) }
                time(power)
                conditions(power)
                Text(tr("O iPhone não consegue acordar um Mac que já dormiu. O pedido vale por 10 minutos; depois disso, ele some sozinho.", "Your iPhone can't wake a Mac that is already asleep. A request is good for 10 minutes, then it goes away on its own.")).font(.footnote).foregroundStyle(Palette.muted)
            } else {
                EmptyCard(title: tr("Nenhuma notícia do Mac", "No news from your Mac"), text: tr("Abra o HeyChomp no Mac, com o iCloud ligado e os pedidos do iPhone aceitos em Ajustes.", "Open HeyChomp on your Mac, with iCloud on and requests from iPhone accepted in Settings."))
            }
        }
        .navigationTitle("Keep Awake").navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.desk.round() }
        .onAppear(perform: load)
        .onChange(of: app.macPower) { if app.powerWish == nil { load() } }
    }

    /// O que está no Mac entra na tela; "até" que já passou vira daqui a uma hora.
    private func load() {
        guard let power = app.macPower else { return }
        plan = app.powerWish?.plan ?? power.plan
        if plan.until <= .now { plan.until = .now.addingTimeInterval(3600) }
    }

    private func state(_ power: MacPower, _ now: Date) -> some View {
        let on = power.isOn(now)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: power.name)
            Text(on ? (power.end.map { Self.left($0.timeIntervalSince(now)) } ?? tr("Sem limite", "No limit")) : tr("Desligado", "Off"))
                .font(.system(size: 44, weight: .thin)).monospacedDigit().contentTransition(.numericText())
            Text(on ? (power.holding ? (power.end.map { tr("Acordado até ", "Awake until ") + AwakeWords.hour($0) } ?? tr("Acordado até você desligar.", "Awake until you turn it off.")) : AwakeWords.waits(power))
                 : tr("O Mac dorme quando quiser.", "Your Mac sleeps as usual."))
                .font(.subheadline).foregroundStyle(on && !power.holding ? Palette.warning : Palette.muted)
            if let wish = app.powerWish {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(now.timeIntervalSince(wish.date) < 30 ? tr("Falando com o Mac", "Talking to your Mac") : tr("O Mac ainda não respondeu. Ele pode estar dormindo ou sem internet.", "Your Mac hasn't answered. It may be asleep or offline.")).font(.footnote).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    if now.timeIntervalSince(wish.date) >= 30 { Button(tr("Cancelar", "Cancel")) { app.dropPowerWish(); load() }.font(.footnote).foregroundStyle(Palette.accent) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private static func left(_ seconds: TimeInterval) -> String { Duration.seconds(max(0, seconds.rounded())).formatted(.time(pattern: .hourMinuteSecond)) }

    private func time(_ power: MacPower) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(title: tr("Por quanto tempo", "For how long"))
            Picker("", selection: $plan.mode) {
                Text(tr("Duração", "Duration")).tag(AwakePlan.Mode.duration)
                Text(tr("Até", "Until")).tag(AwakePlan.Mode.until)
                Text(tr("Sem limite", "No limit")).tag(AwakePlan.Mode.indefinite)
            }.pickerStyle(.segmented).labelsHidden()
            switch plan.mode {
            case .duration:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Self.spans, id: \.self) { minutes in
                        let chosen = plan.minutes == minutes
                        Button { plan.minutes = minutes } label: {
                            Text(AwakeWords.span(minutes)).font(.callout).monospacedDigit().frame(maxWidth: .infinity).frame(height: 44)
                                .foregroundStyle(chosen ? Palette.accent : Palette.ink)
                                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(chosen ? Palette.accent : Palette.track, lineWidth: chosen ? 1.5 : 1) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hapticPlain).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            case .until: DatePicker(tr("Acordado até", "Awake until"), selection: $plan.until, in: Date.now.addingTimeInterval(60)..., displayedComponents: [.date, .hourAndMinute]).font(.callout)
            case .indefinite: Text(tr("Fica acordado até você desligar, aqui ou no Mac.", "Stays awake until you turn it off, here or on the Mac.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            if power.isOn() {
                Button(tr("Desligar", "Turn off")) { app.wantPower(.stop, plan) }.buttonStyle(.chompLarge)
                Button(tr("Recomeçar com este tempo", "Restart with this time")) { app.wantPower(.start, plan) }.buttonStyle(.chompLargeNeutral)
            } else { Button(tr("Manter o Mac acordado", "Keep my Mac awake")) { app.wantPower(.start, plan) }.buttonStyle(.chompLarge) }
        }
        .card()
    }

    private func conditions(_ power: MacPower) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: tr("Condições", "Conditions"))
            toggle(tr("Manter a tela acesa também", "Keep the display on too"), \.keepsDisplay)
            toggle(tr("Só ligado na tomada", "Only on power"), \.onlyOnPower)
            toggle(tr("Só com um monitor externo", "Only with an external display"), \.onlyWithDisplay)
            if power.apps > 0 { Text(tr("Também depende de \(power.apps == 1 ? "um app escolhido" : "\(power.apps) apps escolhidos") no Mac.", "It also depends on \(power.apps == 1 ? "an app" : "\(power.apps) apps") chosen on the Mac.")).font(.footnote).foregroundStyle(Palette.muted) }
        }
        .card()
    }

    /// Uma condição vale na hora, sem recomeçar a contagem.
    private func toggle(_ title: String, _ key: WritableKeyPath<AwakePlan, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { plan[keyPath: key] }, set: { on in
            plan[keyPath: key] = on
            // Um "ligar" que o Mac ainda não viu leva a condição junto.
            app.wantPower(app.powerWish?.act == .start ? .start : .change, plan)
        })).font(.callout)
    }
}
