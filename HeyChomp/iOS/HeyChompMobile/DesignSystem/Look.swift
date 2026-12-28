import SwiftUI

/// Claro, escuro ou igual ao iPhone.
enum Look: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "look"
    var id: String { rawValue }
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    var title: String { self == .system ? tr("Igual ao iPhone", "Same as iPhone") : self == .light ? tr("Claro", "Light") : tr("Escuro", "Dark") }
}

/// O botão de claro e escuro. A tela inteira troca de cor numa passagem só, enquanto o botão está em eclipse.
struct LookToggle: View {
    @AppStorage(Look.key) private var look = Look.dark.rawValue
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        DayNightToggle(isDark: scheme == .dark, words: (tr("Claro", "Light"), tr("Escuro", "Dark")), label: tr("Claro ou escuro", "Light or dark"), calm: calm) { dark in
            let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
            if !calm, let layer = window?.layer {
                let fade = CATransition(); fade.type = .fade; fade.duration = 0.45
                layer.add(fade, forKey: "look")
            }
            Haptics.tap()
            look = (dark ? Look.dark : .light).rawValue
        }
    }
}
