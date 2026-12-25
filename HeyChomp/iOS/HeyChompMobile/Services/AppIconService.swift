import UIKit

/// Troca o ícone do app na tela de início.
///
/// O iOS mostra um aviso do sistema a cada troca; isso é do
/// sistema e não pode ser evitado. No Mac o ícone continua sendo o Chomp
/// (ver `HeyChomp/iOS/ARCHITECTURE.md`).
@MainActor
protocol AppIconService {
    /// Nome do ícone alternativo ativo (`nil` = padrão).
    var currentIconName: String? { get }
    var supportsAlternateIcons: Bool { get }
    func setIcon(named name: String?) async throws
}

/// Implementação com `UIApplication.setAlternateIconName`.
struct SystemAppIconService: AppIconService {
    var currentIconName: String? { UIApplication.shared.alternateIconName }
    var supportsAlternateIcons: Bool { UIApplication.shared.supportsAlternateIcons }

    func setIcon(named name: String?) async throws {
        try await UIApplication.shared.setAlternateIconName(name)
    }
}
