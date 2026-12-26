import SwiftUI

/// Falar ou escrever para o Chomp de verdade. A resposta vem da IA conectada, nunca de um texto pronto.
struct OnboardingTalk: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var activation: ActivationController
    let connected: Bool
    let en: Bool
    let calm: Bool
    let voice: SigVoiceConfiguration
    @Binding var answered: Bool
    let connect: () -> Void
    @State private var conversation: String?
    @State private var text = ""
    @State private var spoke = ""
    @State private var writes = false
    @State private var watched = false
    /// Sem IA conectada, a pessoa perguntou outra coisa.
    @State private var needsAI = false
    @ObservedObject private var player = LessonPlayer.shared
    private let lesson = Lesson.blackHole
    @FocusState private var typing: Bool

    private var sample: String { lesson.title.text(en) }
    private var keys: [String] {
        guard let chord = activation.voiceShortcut else { return [] }
        let modifiers = chord.label.filter { "⌃⌥⇧⌘".contains($0) }.map(String.init)
        return modifiers + (chord.keyLabel.isEmpty ? [] : [chord.keyLabel])
    }
    private var messages: [LocalChatMessage] { talking?.messages ?? [] }
    /// A conversa que responde: quando o Chomp passa o assunto, é a do especialista.
    private var talking: LocalChatConversation? {
        func find(_ id: String?) -> LocalChatConversation? { id.flatMap { id in chat.conversations.first { $0.id == id } } }
        let own = find(conversation)
        return find(own?.messages.last?.handoff?.conversationID) ?? own
    }
    private var question: String? { messages.last { $0.role == .user }?.text }
    private var answer: String? { messages.last.flatMap { $0.role == .assistant && !$0.text.isEmpty ? $0.text : nil } }
    private var thinking: Bool { talking.map { chat.generatingID == $0.id } ?? false }

    var body: some View {
        VStack(spacing: 24) {
            if question != nil { reply }
            else if player.isPreparing || player.isPlaying { preparing }
            else if needsAI { offline }
            else if watched { lessonSeen }
            else if writes || keys.isEmpty { writing }
            else { speaking }
        }
        // As falas ficam prontas enquanto a pessoa lê; a aula abre sem espera.
        .onAppear {
            player.prepare(lesson, english: en, voice: voice)
            activation.introductionLanguage = en ? "en_US" : "pt_BR"
            activation.answersFirst = { heard in
                spoke = heard
                if lesson.answers(heard) { teach(); return true }
                needsAI = !connected
                return !connected
            }
        }
        .onDisappear { activation.answersFirst = nil; activation.introductionLanguage = nil; if player.isPreparing { player.stop() } }
        .onChange(of: activation.transcript) { _, heard in if !heard.isEmpty { spoke = heard } }
        .onChange(of: activation.voiceAnswered) { _, done in if done == true { answered = true } }
        .onChange(of: thinking) { was, now in if was, !now, answer != nil { answered = true } }
    }

    private func teach() {
        needsAI = false
        player.play(lesson, english: en, calm: calm, voice: voice) { _ in watched = true; answered = true }
    }

    private var preparing: some View {
        VStack(spacing: 20) {
            AgentPortrait(persona: .sig, size: 110)
            OnboardingHeading(title: en ? "Let me draw that." : "Deixa eu desenhar.")
            ProgressView().controlSize(.small)
        }
    }

    private var lessonSeen: some View {
        VStack(spacing: 22) {
            AgentPortrait(persona: .sig, size: 110)
            OnboardingHeading(title: en ? "That's how I explain things." : "É assim que eu explico.", detail: en ? "This lesson comes ready-made. For anything else, the AI you connected answers." : "Esta aula já vem pronta. Para o resto, quem responde é a IA que você conectou.")
            Button(en ? "Watch again" : "Ver de novo", action: teach).buttonStyle(IslandActionStyle(height: 34))
        }
    }

    private var photoNote: some View {
        Text(verbatim: en ? "If you allowed screen access, the ending plays with a picture of your screen. It stays in memory and is thrown away. Esc closes the lesson." : "Se você liberou o acesso à tela, o final brinca com uma foto dela, que fica só na memória e é descartada. Esc fecha a aula.")
            .font(.system(size: 12)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center).frame(maxWidth: 520)
    }

    private var speaking: some View {
        VStack(spacing: 22) {
            OnboardingHeading(title: en ? "Now ask me:" : "Agora pergunte:", detail: nil)
            Text(verbatim: "“\(sample)”").font(.system(size: 28, weight: .light)).multilineTextAlignment(.center)
            HStack(spacing: 12) { ForEach(keys, id: \.self) { KeyCap(label: $0, pressed: activation.isListening) } }
                .animation(.spring(duration: 0.2), value: activation.isListening).accessibilityElement(children: .ignore).accessibilityLabel(activation.voiceShortcut?.label ?? "")
            IslandWave(meter: activation.meter, height: 38).opacity(activation.isListening ? 1 : 0.25)
            VStack(spacing: 8) {
                if spoke.isEmpty {
                    Text(verbatim: en ? "Hold the keys and talk." : "Segure as teclas e fale.").font(.system(size: 16))
                    Text(verbatim: activation.isListening ? (en ? "Listening… release to send" : "Ouvindo… solte para enviar") : (en ? "I listen only while you hold them. The answer comes out loud." : "Só ouço enquanto você segura. A resposta vem em voz alta."))
                        .font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                } else {
                    Text(verbatim: "“\(spoke)”").font(.system(size: 17)).multilineTextAlignment(.center).lineLimit(3)
                    Text(verbatim: activation.voiceAnswered == false
                         ? (en ? "I heard you, but the answer didn't come. Hold the keys and try again, or type." : "Ouvi você, mas a resposta não veio. Segure as teclas e tente de novo, ou escreva.")
                         : (en ? "The answer shows up on Chomp's widget." : "A resposta aparece no widget do Chomp.")).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                }
                if let issue = activation.voicePermissionIssue {
                    Text(verbatim: issue.localizedDescription).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
                    if let url = activation.voicePermissionSettingsURL { Link(en ? "Open System Settings" : "Abrir Ajustes do Sistema", destination: url).font(.system(size: 13)) }
                }
            }
            Button(en ? "I'd rather type" : "Prefiro escrever") { writes = true; typing = true }.buttonStyle(IslandActionStyle(height: 34))
            photoNote
        }
    }

    private var writing: some View {
        VStack(spacing: 20) {
            OnboardingHeading(title: en ? "Now ask me:" : "Agora pergunte:")
            field
            Button { text = sample; send() } label: { Text(verbatim: "“\(sample)”") }.buttonStyle(IslandActionStyle(height: 34))
            if let notice = chat.notice { Text(LocalizedStringKey(notice)).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center) }
            if !keys.isEmpty { Button(en ? "I'd rather talk" : "Prefiro falar") { writes = false }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
            photoNote
        }.onAppear { typing = true }
    }

    private var field: some View {
        HStack(spacing: 10) {
            AgentPortrait(persona: .sig, size: 26)
            TextField(en ? "Ask Chomp…" : "Peça ao Chomp…", text: $text).textFieldStyle(.plain).font(.system(size: 15)).focused($typing).onSubmit(send)
            Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)) }.buttonStyle(AgentChatSendStyle())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || thinking).accessibilityLabel(en ? "Send" : "Enviar")
        }
        .padding(.leading, 14).padding(.trailing, 7).frame(maxWidth: 520).frame(height: 50)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1) }
    }

    private var reply: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    AgentRingAvatar(persona: talking?.persona ?? .sig, size: 28); Text(verbatim: talking?.persona.title ?? "Chomp").font(.system(size: 14))
                    Spacer()
                    if thinking { ProgressView().controlSize(.small); Text(en ? "answering…" : "respondendo…").font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                    else if let by = messages.last?.answeredBy { Text(verbatim: by).font(.system(size: 12)).foregroundStyle(CompanionStyle.muted) }
                }
                if let question { Text(verbatim: question).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
                if let answer { ScrollView { AgentMarkdownView(markdown: answer).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 250).fixedSize(horizontal: false, vertical: true) }
                else if !thinking { Text(LocalizedStringKey(chat.notice ?? (en ? "No answer came. Try again." : "Não veio resposta. Tente de novo."))).font(.system(size: 14)) }
            }
            .padding(20).background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1) }
            field.disabled(thinking)
            Text(en ? "Chomp calls whoever knows the subject. This conversation stays in Conversations." : "O Chomp chama quem entende do assunto. Esta conversa fica em Conversas.").font(.system(size: 13)).foregroundStyle(CompanionStyle.muted)
        }
    }

    private var offline: some View {
        VStack(spacing: 22) {
            AgentPortrait(persona: .sig, size: 110)
            OnboardingHeading(title: en ? "I still have no AI to answer with." : "Ainda não tenho uma IA para responder.", detail: en ? "Connect one, or go on and do it later in Settings." : "Conecte uma, ou siga e faça isso depois em Ajustes.")
            HStack(spacing: 10) {
                Button(en ? "Connect an AI" : "Conectar uma IA", action: connect).buttonStyle(IslandActionStyle(height: 36))
                Button(en ? "Ask about black holes" : "Perguntar dos buracos negros") { needsAI = false; spoke = "" }.buttonStyle(IslandActionStyle(height: 36))
            }
        }
    }

    private func send() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !thinking else { return }
        text = ""
        if lesson.answers(words) { teach(); return }
        guard connected else { needsAI = true; return }
        Task {
            if conversation == nil { conversation = await chat.create(.sig) } else if let conversation { chat.select(conversation) }
            guard let conversation else { text = words; return }
            chat.draft = words; chat.send(to: conversation)
            if !thinking, question == nil { text = words }
        }
    }
}
