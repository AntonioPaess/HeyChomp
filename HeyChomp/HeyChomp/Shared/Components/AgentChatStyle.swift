import SwiftUI

// Adapted from Coucou's MIT CardBackground, ChatBubble, TypingDotsView and
// SendButtonStyle (71b773f08101237e1ec950efdaee17a626c830e6), upgraded with
// Chomp's Apple-like glassmorphic Ada Room design system.
// Copyright (c) 2026 Louis Raillé. See THIRD_PARTY_NOTICES.md.
enum AgentChatColor {
    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

struct AgentChatBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.islandPreview) private var preview

    var body: some View {
        // The chat sits on the black floor; its frame (glass or not) comes from the page.
        Color.clear
    }
}

struct AgentChatBubble: View {
    let message: CodingMessage
    var isStreaming = false
    var shops = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.islandPreview) private var preview
    @Environment(\.islandReduceMotion) private var reduceMotion

    var body: some View {
        if !message.text.isEmpty {
            let disclosure = AdaThoughtDisclosure.parse(message.text)
            HStack(alignment: .bottom, spacing: 8) {
                if message.role == .user {
                    Spacer(minLength: 42)
                    Text(verbatim: message.text)
                        .font(.system(size: 14))
                        .foregroundStyle(CompanionStyle.ink)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        // Your words: a quiet glass pill on the right (no colour fill).
                        .background(CompanionStyle.edge.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(CompanionStyle.edge.opacity(0.10), lineWidth: 0.7)
                        }
                        .frame(maxWidth: 520, alignment: .trailing)
                        
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Group {
                            if isStreaming {
                                Text(verbatim: disclosure.visibleReply + " ▌")
                                    .font(AdaRoomTheme.bodyFont(size: 13))
                                    .foregroundStyle(AdaRoomTheme.assistantTextColor(for: scheme))
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if message.role == .tool {
                                Text(verbatim: disclosure.visibleReply)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(AdaRoomTheme.assistantTextColor(for: scheme).opacity(0.88))
                                    .textSelection(.enabled)
                            } else {
                                AgentMarkdownView(markdown: disclosure.visibleReply, shops: shops)
                            }
                        }
                        // The reply is plain, readable text, like a document (no bubble).
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                    }
                    Spacer(minLength: 16)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97)))

        }
    }
}

struct AgentTypingDots: View {
    @Environment(\.islandPreview) private var preview
    @Environment(\.islandReduceMotion) private var reduced
    @State private var phase = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [CompanionStyle.edge.opacity(0.9), CompanionStyle.edge.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 5.5, height: 5.5)
                    .scaleEffect(phase ? 1.25 : 0.65)
                    .animation(preview || reduced ? nil : .easeInOut(duration: 0.45).repeatForever().delay(Double(index) * 0.14), value: phase)
            }
        }.padding(.horizontal, 2).padding(.vertical, 4).onAppear { if !preview && !reduced { phase = true } }
    }
}

struct AgentChatSendStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 30, height: 30)
            .foregroundStyle(CompanionStyle.accentOnFill)
            .background(CompanionStyle.accent, in: Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(AdaRoomTheme.springAnimation, value: configuration.isPressed)
    }
}
