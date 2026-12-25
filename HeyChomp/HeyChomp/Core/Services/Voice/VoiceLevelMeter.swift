import Foundation
import SwiftUI

/// As últimas amostras do microfone, de 0 a 1, para desenhar a onda enquanto alguém fala.
@MainActor final class VoiceLevelMeter: ObservableObject {
    static let count = 22
    @Published private(set) var levels = [Double](repeating: 0, count: count)
    private var last = -Double.infinity
    func push(decibels: Double, at time: Double) {
        guard decibels.isFinite, time - last >= 0.05 || time < last else { return }
        last = time
        levels.removeFirst(); levels.append(Self.level(decibels))
    }
    func reset() { last = -.infinity; levels = [Double](repeating: 0, count: Self.count) }
    /// Só para imagens e testes: uma onda parada, sem abrir o microfone.
    func preview(_ values: [Double]) { levels = values }
    static func level(_ decibels: Double) -> Double { min(1, max(0, (decibels + 55) / 45)) }
}
