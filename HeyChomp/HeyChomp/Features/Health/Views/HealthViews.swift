import SwiftUI

/// O que cabe num cartão pequeno: a prontidão, senão o sono, senão os passos. Dado velho não
/// passa por dado de hoje.
struct HealthBrief: Equatable {
    var value: String
    var detail: String
    var quiet = false

    init(_ snapshot: HealthSnapshot, now: Date = .now, en: Bool) {
        let insights = snapshot.insights(now: now), day = insights.today, locale = Locale(identifier: en ? "en_US" : "pt_BR")
        let slept = day?.sleepMinutes.map { (en ? "slept " : "dormiu ") + HealthText.span($0) }
        let walked = day?.steps.map { $0.formatted(.number.locale(locale)) }
        if let score = insights.readiness {
            value = "\(score)"; detail = [en ? "readiness" : "prontidão", slept].compactMap { $0 }.joined(separator: " · ")
        } else if let minutes = day?.sleepMinutes {
            value = HealthText.span(minutes); detail = [en ? "of sleep" : "de sono", walked.map { $0 + (en ? " steps" : " passos") }].compactMap { $0 }.joined(separator: " · ")
        } else if let walked {
            value = walked; detail = en ? "steps today" : "passos hoje"
        } else {
            value = en ? "No reading today" : "Sem leitura hoje"; detail = Self.age(snapshot.readAt, now: now, en: en); quiet = true
        }
    }
    static func age(_ date: Date, now: Date, en: Bool) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60)), hours = minutes / 60, days = hours / 24
        if minutes < 1 { return en ? "read just now" : "lido agora" }
        let span = minutes < 60 ? "\(minutes) min" : hours < 24 ? "\(hours) h" : en ? "\(days) \(days == 1 ? "day" : "days")" : "\(days) \(days == 1 ? "dia" : "dias")"
        return en ? "read \(span) ago" : "lido há \(span)"
    }
}

/// O cartão de Saúde do Hoje. Só existe com dado recebido.
struct HealthFigure: View {
    let snapshot: HealthSnapshot
    let en: Bool
    let action: () -> Void
    var body: some View {
        let brief = HealthBrief(snapshot, en: en)
        DayFigure(title: en ? "Health" : "Saúde", value: brief.value, detail: brief.detail, quiet: brief.quiet, action: action) {
            MiniBars(values: snapshot.insights(now: .now).lastDays(7).map { $0?.sleepMinutes ?? 0 })
        }
    }
}

/// No alto da página da Rita, até a pessoa decidir. O texto inteiro à vista vale como o pedido: um toque permite.
struct HealthInvite: View {
    @ObservedObject var model: HealthViewModel
    let en: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            AgentRingAvatar(persona: .rita, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(en ? "Let Rita answer about your health?" : "Deixar a Rita responder sobre a sua saúde?").font(.system(size: 15, weight: .medium))
                Text(en ? "When you ask, she sends what this Mac got from Apple Health (sleep, activity, calories, heart, workouts and body) to the AI connected to this Mac, on that company's servers. Spoken answers also go through Microsoft's voice service. You can stop at any time."
                     : "Quando você perguntar, ela manda o que este Mac recebeu do app Saúde (sono, atividade, calorias, coração, treinos e corpo) para a IA conectada neste Mac, nos servidores da empresa dela. Resposta em voz alta também passa pelo serviço de voz da Microsoft. Dá para parar quando quiser.")
                    .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(en ? "Allow" : "Permitir") { model.letTeamUse(true) }.buttonStyle(IslandActionStyle(primary: true, height: 34)).fixedSize()
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).dashCard()
    }
}

/// Saúde na página da Rita: prontidão, sono e a semana, com a origem e o botão de apagar embaixo.
struct HealthBoard: View {
    @ObservedObject var model: HealthViewModel
    let snapshot: HealthSnapshot
    let en: Bool
    @State private var confirming = false
    private var insights: HealthInsights { snapshot.insights(now: .now) }
    private var locale: Locale { Locale(identifier: en ? "en_US" : "pt_BR") }

    var body: some View {
        VStack(spacing: 10) {
            PageRow(height: 224) { readiness; sleep; week }
            HStack(spacing: 12) {
                Text(verbatim: model.eraseFailed ? (en ? "Could not delete the file. Try again." : "Não consegui apagar o arquivo. Tente de novo.")
                    : [snapshot.device, HealthBrief.age(snapshot.readAt, now: .now, en: en), en ? "saved only on this Mac" : "guardado só neste Mac"].joined(separator: " · "))
                Spacer(minLength: 0)
                if model.teamUses { Button(en ? "Rita uses it in chat · Stop" : "Rita usa na conversa · Parar") { model.letTeamUse(false) }.buttonStyle(.plain).foregroundStyle(CompanionStyle.ink) }
                Button(en ? "Delete from this Mac" : "Apagar deste Mac") { confirming = true }.buttonStyle(.plain).foregroundStyle(CompanionStyle.ink)
            }.font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).padding(.horizontal, 4)
        }
        .confirmationDialog(en ? "Delete health data from this Mac?" : "Apagar os dados de saúde deste Mac?", isPresented: $confirming) {
            Button(en ? "Delete" : "Apagar", role: .destructive) { model.erase() }
        } message: { Text(en ? "Nothing changes in Apple Health on your iPhone. If the iPhone is still set to send health, it comes back." : "Nada muda no app Saúde do iPhone. Se o iPhone ainda estiver enviando a saúde, ela volta.") }
    }

    private var readiness: some View {
        let parts = insights.readinessParts
        return PageCard(title: en ? "Readiness" : "Prontidão", spacing: 6) {
            Text(verbatim: insights.readiness.map(String.init) ?? "–").font(.system(size: 44, weight: .thin)).monospacedDigit()
            Text(verbatim: insights.readinessPhrase(en) ?? (en ? "Needs two readings from today and \(HealthInsights.baselineDays) days of history" : "Precisa de duas medidas de hoje e de \(HealthInsights.baselineDays) dias de histórico"))
                .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            ForEach(parts, id: \.self) { part in
                HStack { Text(verbatim: part.short(en).name).foregroundStyle(CompanionStyle.muted); Spacer(minLength: 4); Text(verbatim: part.short(en).value).monospacedDigit() }
                    .font(.system(size: 12)).lineLimit(1).contentShape(Rectangle()).help(part.title(en) + ": " + part.detail(en))
                    .accessibilityElement().accessibilityLabel(part.title(en) + ", " + part.detail(en))
            }
        }.help(en ? "Average of the parts below. A HeyChomp rule, not a medical exam." : "Média das partes abaixo. É uma regra do HeyChomp, não um exame.")
    }

    private var sleep: some View {
        let nights = insights.lastDays(7), today = nights.last ?? nil
        let hours = today.flatMap { day in day.sleepStart.flatMap { start in day.sleepEnd.map { clock(start) + (en ? " to " : " às ") + clock($0) } } }
        return PageCard(title: en ? "Sleep" : "Sono", spacing: 6) {
            Text(verbatim: today?.sleepMinutes.map(HealthText.span) ?? "–").font(.system(size: 44, weight: .thin)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: today?.sleepMinutes == nil ? (en ? "No reading last night" : "Sem leitura desta noite") : hours ?? (en ? "last night" : "esta noite")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            MiniBars(values: nights.map { $0?.sleepMinutes ?? 0 }).padding(.top, 8)
        }
    }

    private var week: some View {
        let training = insights.trainingWeek
        let rows: [(String, String?, Int?)] = [
            (en ? "Steps" : "Passos", insights.week { $0.steps.map(Double.init) }.map { Int($0.current).formatted(.number.locale(locale)) }, insights.week { $0.steps.map(Double.init) }?.change),
            (en ? "Training" : "Treino", training.current > 0 || training.previous != nil ? HealthText.span(Int(training.current)) : nil, training.change),
            (en ? "Resting" : "Em repouso", insights.week(\.restingHeart).map { "\(Int($0.current.rounded())) bpm" }, insights.week(\.restingHeart)?.change),
            (en ? "Variability" : "Variabilidade", insights.week(\.variability).map { "\(Int($0.current.rounded())) ms" }, insights.week(\.variability)?.change),
        ]
        return PageCard(title: en ? "7 days" : "7 dias", spacing: 4) { Text(en ? "change" : "variação").help(en ? "Against the 7 days before" : "Contra os 7 dias anteriores") } content: {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { at in
                    HStack(spacing: 8) {
                        Text(verbatim: rows[at].0).foregroundStyle(CompanionStyle.muted).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Text(verbatim: rows[at].1 ?? (en ? "no reading" : "sem leitura")).monospacedDigit().foregroundStyle(rows[at].1 == nil ? CompanionStyle.muted : CompanionStyle.ink)
                        Text(verbatim: rows[at].2.map { $0 == 0 ? "=" : ($0 > 0 ? "+" : "−") + "\(abs($0))%" } ?? "").monospacedDigit().foregroundStyle(CompanionStyle.muted).frame(width: 48, alignment: .trailing)
                    }.font(.system(size: 13)).lineLimit(1).pageLine(first: at == 0)
                }
            }.frame(maxHeight: .infinity)
        }
    }
    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        style.timeZone = snapshot.calendar.timeZone
        return date.formatted(style)
    }
}
