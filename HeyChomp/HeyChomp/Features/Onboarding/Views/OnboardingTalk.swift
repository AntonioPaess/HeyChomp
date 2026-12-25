import SwiftUI

/// Falar ou escrever para o Chomp de verdade. A resposta vem da IA conectada, nunca de um texto pronto.
struct OnboardingTalk: View {
    @ObservedObject var chat: LocalChatViewModel
    @ObservedObject var activation: ActivationController
    let connected: Bool
    let en: Bool
    @Binding var answered: Bool
    let connect: () -> Void
    @State private var conversation: String?
    @State private var text = ""
    @State private var spoke = ""
    @State private var writes = false
    @FocusState private var typing: Bool

    private var sample: String { en ? "How much free space does my Mac have?" : "Quanto espaço livre tem no meu Mac?" }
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
            if !connected { offline }
            else if question != nil { reply }
            else if writes || keys.isEmpty { writing }
            else { speaking }
        }
        .onChange(of: activation.transcript) { _, heard in if !heard.isEmpty { spoke = heard } }
        .onChange(of: activation.voiceAnswered) { _, done in if done == true { answered = true } }
        .onChange(of: thinking) { was, now in if was, !now, answer != nil { answered = true } }
    }

    private var speaking: some View {
        VStack(spacing: 22) {
            OnboardingHeading(title: en ? "Hold the keys and talk." : "Segure as teclas e fale.")
            HStack(spacing: 12) { ForEach(keys, id: \.self) { KeyCap(label: $0, pressed: activation.isListening) } }
                .animation(.spring(duration: 0.2), value: activation.isListening).accessibilityElement(children: .ignore).accessibilityLabel(activation.voiceShortcut?.label ?? "")
            IslandWave(meter: activation.meter, height: 38).opacity(activation.isListening ? 1 : 0.25)
            VStack(spacing: 8) {
                if spoke.isEmpty {
                    (Text(verbatim: en ? "Say: " : "Diga: ").foregroundStyle(CompanionStyle.ink.opacity(0.8)) + Text(verbatim: "“\(sample)”").fontWeight(.medium)).font(.system(size: 16))
                    Text(verbatim: activation.isListening ? (en ? "Listening… release to send" : "Ouvindo… solte para enviar") : (en ? "I listen only while you hold them. Chomp answers out loud, on the widget." : "Só ouço enquanto você segura. O Chomp responde em voz alta, no widget."))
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
        }
    }

    private var writing: some View {
        VStack(spacing: 20) {
            OnboardingHeading(title: en ? "Write to me." : "Escreva para mim.", detail: en ? "The answer comes from the AI you connected." : "A resposta vem da IA que você conectou.")
            field
            Button { text = sample; send() } label: { Text(verbatim: "“\(sample)”") }.buttonStyle(IslandActionStyle(height: 34))
            if let notice = chat.notice { Text(LocalizedStringKey(notice)).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted).multilineTextAlignment(.center) }
            if !keys.isEmpty { Button(en ? "I'd rather talk" : "Prefiro falar") { writes = false }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(CompanionStyle.muted) }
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
            Button(en ? "Connect an AI" : "Conectar uma IA", action: connect).buttonStyle(IslandActionStyle(height: 36))
        }
    }

    private func send() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !thinking else { return }
        text = ""
        Task {
            if conversation == nil { conversation = await chat.create(.sig) } else if let conversation { chat.select(conversation) }
            guard let conversation else { text = words; return }
            chat.draft = words; chat.send(to: conversation)
            if !thinking, question == nil { text = words }
        }
    }
}
