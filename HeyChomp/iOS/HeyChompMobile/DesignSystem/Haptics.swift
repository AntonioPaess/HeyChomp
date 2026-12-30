import SwiftUI
import UIKit

/// Retorno tátil do app: um toque leve em todo botão, um tique ao trocar de opção,
/// sucesso ao entrar e ao concluir, aviso forte ao confirmar Apagar conta.
///
/// O iPhone só vibra se "Tato do sistema" estiver ligado em Ajustes, por isso não há
/// preferência própria. No simulador nada vibra. Interruptores (`Toggle`) e menus já
/// têm o retorno do sistema e não passam por aqui.
@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)

    static func tap() {
        light.impactOccurred()
    }

    /// Mais firme que o toque comum: começou a ouvir.
    static func press() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// Dispara o toque quando a ação roda, e não quando o dedo encosta: rolar uma lista
/// por cima dos botões não vibra, e o VoiceOver também recebe o retorno.
private struct HapticTrigger: View {
    let configuration: PrimitiveButtonStyleConfiguration

    var body: some View {
        Button(role: configuration.role) {
            Haptics.tap()
            configuration.trigger()
        } label: {
            configuration.label
        }
    }
}

/// Aparência padrão do sistema. É o estilo aplicado na raiz do app.
struct HapticButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HapticTrigger(configuration: configuration)
    }
}

/// O `.plain` do sistema com toque. Um `.plain` puro substitui o estilo da raiz e
/// deixa o botão mudo, então use sempre este.
struct HapticPlainButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HapticTrigger(configuration: configuration).buttonStyle(.plain)
    }
}

extension PrimitiveButtonStyle where Self == HapticButtonStyle {
    static var haptic: HapticButtonStyle { HapticButtonStyle() }
}

extension PrimitiveButtonStyle where Self == HapticPlainButtonStyle {
    static var hapticPlain: HapticPlainButtonStyle { HapticPlainButtonStyle() }
}

/// Botões do app: retângulo de canto suave, menta só na ação principal.
struct ChompButtonStyle: PrimitiveButtonStyle {
    enum Kind { case primary, neutral, light, danger }

    var kind: Kind
    var isLarge = false

    func makeBody(configuration: Configuration) -> some View {
        HapticTrigger(configuration: configuration).buttonStyle(Surface(kind: kind, isLarge: isLarge))
    }

    private struct Surface: ButtonStyle {
        let kind: Kind
        let isLarge: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(isLarge ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(!isEnabled ? Palette.muted : kind == .neutral ? Palette.ink : kind == .light ? Palette.page : Palette.onAccent)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, isLarge ? 15 : 11)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: isLarge ? 16 : 12, style: .continuous).fill(isEnabled ? fill : Palette.raised))
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .animation(Motion.feedback, value: configuration.isPressed)
        }

        private var fill: Color {
            switch kind {
            case .primary: Palette.accent
            case .neutral: Palette.raised
            case .light: Palette.ink
            case .danger: Palette.destructive
            }
        }
    }
}

extension PrimitiveButtonStyle where Self == ChompButtonStyle {
    static var chompPrimary: ChompButtonStyle { ChompButtonStyle(kind: .primary) }
    static var chompSecondary: ChompButtonStyle { ChompButtonStyle(kind: .neutral) }
    static var chompLight: ChompButtonStyle { ChompButtonStyle(kind: .light) }
    static var chompLarge: ChompButtonStyle { ChompButtonStyle(kind: .primary, isLarge: true) }
    static var chompLargeNeutral: ChompButtonStyle { ChompButtonStyle(kind: .neutral, isLarge: true) }
}
