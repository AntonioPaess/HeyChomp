import AppKit

/// Trackpad feedback for direct manipulation in the island and its editors.
/// macOS plays it only on a Force Touch trackpad while a finger is down, and
/// follows the system "Force Click and haptic feedback" setting, so it belongs
/// in drags: a ruler step, a mark reached, a drop target entered.
enum IslandHapticPattern: Equatable, Sendable {
    /// A mark or an edge was reached (labelled minute, end of the ruler, drop slot).
    case alignment
    /// The value moved by one step.
    case levelChange
}

@MainActor
protocol IslandHapticPerforming: AnyObject {
    func perform(_ pattern: IslandHapticPattern)
}

@MainActor
final class SystemIslandHapticPerformer: IslandHapticPerforming {
    func perform(_ pattern: IslandHapticPattern) {
        let feedback: NSHapticFeedbackManager.FeedbackPattern = switch pattern {
        case .alignment: .alignment
        case .levelChange: .levelChange
        }
        NSHapticFeedbackManager.defaultPerformer.perform(feedback, performanceTime: .now)
    }
}

@MainActor
final class IslandHaptics {
    static let shared = IslandHaptics()

    private let performer: IslandHapticPerforming
    private let minimumInterval: TimeInterval
    private let now: () -> TimeInterval
    private var lastPlayed: TimeInterval?

    /// A fast drag across the 1...180 ruler crosses many steps per frame; the
    /// interval keeps those from blurring into one long buzz.
    init(performer: IslandHapticPerforming = SystemIslandHapticPerformer(),
         minimumInterval: TimeInterval = 0.035,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.performer = performer
        self.minimumInterval = minimumInterval
        self.now = now
    }

    func play(_ pattern: IslandHapticPattern?) {
        guard let pattern else { return }
        let time = now()
        // A mark always plays: dropping it to the interval would lose the one
        // tick that tells the hand it reached 25 min or the end of the ruler.
        if pattern == .levelChange, let lastPlayed, time - lastPlayed < minimumInterval { return }
        lastPlayed = time
        performer.perform(pattern)
    }

    /// Feedback for a snapping ruler: alignment on a labelled mark or an end,
    /// one level tick for any other step, nothing when the value did not move.
    nonisolated static func rulerPattern(from old: Double, to new: Double,
                                         range: ClosedRange<Double>, marks: [Double]) -> IslandHapticPattern? {
        guard old != new else { return nil }
        if new == range.lowerBound || new == range.upperBound || marks.contains(new) { return .alignment }
        return .levelChange
    }
}
