import SwiftUI

/// "Me ensine a sua voz": três frases em voz alta. As palavras acendem quando são ouvidas.
struct OnboardingVoice: View {
    @ObservedObject var lesson: VoiceLesson
    let en: Bool
    let animates: Bool

    var body: some View {
        VStack(spacing: 26) {
            CompanionCharacter(size: 150, avatar: .sig, animates: animates, animation: mood).frame(width: 190, height: 170)
            switch lesson.phase {
            case .intro: intro
            case .done: done
            default: reading
            }
        }
        .animation(animates ? .smooth(duration: 0.35) : nil, value: lesson.phase).animation(animates ? .smooth(duration: 0.35) : nil, value: lesson.index)
    }

    private var mood: CompanionAnimation? {
        switch lesson.phase { case .passed: .happy; case .done: .proud; case .intro: .hello; default: nil }
    }

    private var intro: some View {
        VStack(spacing: 18) {
            OnboardingHeading(title: en ? "Teach me your voice." : "Me ensine a sua voz.", detail: en ? "Read three short sentences aloud. I learn how names sound when you say them." : "Leia três frases curtas em voz alta. Eu aprendo como os nomes soam quando você fala.")
            Text(en ? "The microphone opens only during each sentence. The audio is not kept." : "O microfone só abre durante cada frase. O áudio não fica guardado.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
            if !lesson.learned.isEmpty { words }
        }
    }

    @ViewBuilder private var reading: some View {
        if let phrase = lesson.phrase {
            VStack(spacing: 20) {
                Text(en ? "Say" : "Diga").font(.system(size: 14)).foregroundStyle(CompanionStyle.muted)
                line(phrase).font(.system(size: 28, weight: .light)).multilineTextAlignment(.center).lineSpacing(5).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 600, minHeight: 76)
                    .id(lesson.index).transition(.opacity).accessibilityLabel(phrase.text)
                HStack(spacing: 7) {
                    ForEach(lesson.phrases.indices, id: \.self) { Circle().fill($0 < lesson.index || $0 == lesson.index && lesson.phase == .passed ? CompanionStyle.accent : Color.white.opacity($0 == lesson.index ? 0.6 : 0.2)).frame(width: 7, height: 7) }
                }.accessibilityElement(children: .ignore).accessibilityLabel(en ? "Sentence \(lesson.index + 1) of \(lesson.phrases.count)" : "Frase \(lesson.index + 1) de \(lesson.phrases.count)")
                status.frame(minHeight: 62, alignment: .top)
            }
        }
    }

    private func line(_ phrase: VoicePhrase) -> Text {
        let hit = lesson.phase == .passed ? nil : Set(phrase.matches(lesson.heard).map(\.said))
        var word = -1
        return phrase.text.split(separator: " ").reduce(Text(verbatim: "")) { text, piece in
            word += 1
            let on = hit?.contains(word) ?? true
            return text + Text(verbatim: (word == 0 ? "" : " ") + piece).foregroundStyle(on ? CompanionStyle.ink : CompanionStyle.ink.opacity(0.42))
        }
    }

    @ViewBuilder private var status: some View {
        switch lesson.phase {
        case .preparing: note(en ? "Opening the microphone…" : "Abrindo o microfone…")
        case .listening:
            VStack(spacing: 10) { IslandWave(meter: lesson.meter, height: 30); note(en ? "Listening" : "Ouvindo") }
        case .passed: note(en ? "Got it." : "Entendi.")
        case .unclear: again(en ? "I didn't quite get that. Try again." : "Não entendi muito bem. Tente de novo.")
        case .silent: again(en ? "I didn't hear anything. Check the microphone and try again." : "Não ouvi nada. Confira o microfone e tente de novo.")
        case .blocked(let message):
            VStack(spacing: 10) {
                Text(LocalizedStringKey(message)).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button(en ? "Try again" : "Tentar de novo") { lesson.retry() }.buttonStyle(IslandActionStyle(primary: true, height: 34))
                    if let url = lesson.settings { Link(en ? "Open System Settings" : "Abrir Ajustes do Sistema", destination: url).font(.system(size: 13)) }
                }
            }
        case .intro, .done: EmptyView()
        }
    }
    private func note(_ text: String) -> some View { Text(verbatim: text).font(.system(size: 14)).foregroundStyle(CompanionStyle.muted) }
    private func again(_ text: String) -> some View {
        VStack(spacing: 10) {
            note(text)
            HStack(spacing: 10) {
                Button(en ? "Try again" : "Tentar de novo") { lesson.retry() }.buttonStyle(IslandActionStyle(primary: true, height: 34))
                Button(en ? "Next sentence" : "Próxima frase") { lesson.skipPhrase() }.buttonStyle(IslandActionStyle(height: 34))
            }
        }
    }

    private var done: some View {
        VStack(spacing: 18) {
            OnboardingHeading(title: en ? "Your voice is ready." : "A sua voz está pronta.", detail: lesson.learned.isEmpty ? (en ? "I understood every name. Nothing to correct." : "Entendi os nomes sem trocar nenhum. Nada para corrigir.") : (en ? "From now on I correct these names when you talk or dictate." : "Daqui em diante, eu corrijo estes nomes quando você falar ou ditar."))
            if !lesson.learned.isEmpty { words }
        }
    }
    private var words: some View {
        VStack(spacing: 12) {
            ChipFlow { ForEach(lesson.learned, id: \.heard) { word in
                (Text(verbatim: word.heard).foregroundStyle(CompanionStyle.muted) + Text(verbatim: "  →  ").foregroundStyle(CompanionStyle.muted) + Text(verbatim: word.right)).font(.system(size: 14))
                    .padding(.horizontal, 14).frame(height: 34).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityElement(children: .ignore).accessibilityLabel(en ? "\(word.heard) becomes \(word.right)" : "\(word.heard) vira \(word.right)")
            } }.fixedSize()
            Button(en ? "Forget these words" : "Esquecer estas palavras") { lesson.forget() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
        }
    }
}
