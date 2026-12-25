import ActivityKit
import Foundation

/// Mantém a Live Activity igual ao foco salvo.
@MainActor
enum FocusLive {
    static func sync(_ focus: FocusTimer) async {
        let running = Activity<FocusActivity>.activities
        guard focus.isActive else {
            for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let left = focus.remaining(at: .now), end = Date.now.addingTimeInterval(left)
        let state = FocusActivity.ContentState(start: end.addingTimeInterval(-Double(focus.minutes) * 60), end: end, paused: focus.pausedRemaining)
        let content = ActivityContent(state: state, staleDate: focus.isPaused ? nil : end)
        if let activity = running.first { await activity.update(content) }
        else if ActivityAuthorizationInfo().areActivitiesEnabled { _ = try? Activity.request(attributes: FocusActivity(minutes: focus.minutes), content: content) }
    }
}
