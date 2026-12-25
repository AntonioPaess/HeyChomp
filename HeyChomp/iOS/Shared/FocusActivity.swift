#if os(iOS)
import ActivityKit
import Foundation

/// Foco da Rita na tela bloqueada e na Dynamic Island.
struct FocusActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
        /// Segundos que faltam, só quando está pausado.
        var paused: TimeInterval?
    }

    var minutes: Int
}
#endif
