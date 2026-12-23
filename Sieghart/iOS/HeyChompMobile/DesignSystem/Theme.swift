import SwiftUI

/// Medidas. Cartão com raio 24 e respiro de 8 até o item de dentro, que fica com 16: cantos concêntricos.
enum Metrics {
    static let screenPadding: CGFloat = 18
    static let cardRadius: CGFloat = 24
    static let insetRadius: CGFloat = 16
    static let spacing: CGFloat = 12
}

/// Fonte do sistema. Números e títulos grandes em peso leve.
enum Typography {
    static let title = Font.largeTitle.weight(.light)
    static let agentName = Font.title2
    static let number = Font.title.weight(.light)
    static let hero = Font.system(size: 58, weight: .thin)
    static let headline = Font.headline
    static let body = Font.body
    static let callout = Font.subheadline
    static let footnote = Font.footnote
}

enum Motion {
    static let feedback = Animation.easeOut(duration: 0.14)
    static let page = Animation.easeOut(duration: 0.22)
}
