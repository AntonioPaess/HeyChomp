import AppKit
import Testing

@MainActor private final class RecordingHapticPerformer: IslandHapticPerforming {
    var played: [IslandHapticPattern] = []
    func perform(_ pattern: IslandHapticPattern) { played.append(pattern) }
}

extension LogicTests {
    @Suite(.tags(.interactions)) @MainActor struct IslandHapticsTests {
        @Test("G34.01 ruler: nothing without a move, alignment on marks and ends, a level tick otherwise")
        func rulerPattern() {
            let marks: [Double] = [5, 15, 25, 35, 45, 60]
            #expect(IslandHaptics.rulerPattern(from: 25, to: 25, range: 5...60, marks: marks) == nil)
            #expect(IslandHaptics.rulerPattern(from: 20, to: 25, range: 5...60, marks: marks) == .alignment)
            #expect(IslandHaptics.rulerPattern(from: 25, to: 30, range: 5...60, marks: marks) == .levelChange)
            #expect(IslandHaptics.rulerPattern(from: 2, to: 1, range: 1...180, marks: []) == .alignment)
            #expect(IslandHaptics.rulerPattern(from: 179, to: 180, range: 1...180, marks: []) == .alignment)
            #expect(IslandHaptics.rulerPattern(from: 40, to: 41, range: 1...180, marks: [1, 30, 60]) == .levelChange)
        }

        @Test("G34.02 fast steps are spaced out, marks always play, a missing pattern plays nothing")
        func spacing() {
            let performer = RecordingHapticPerformer()
            var clock: TimeInterval = 100
            let haptics = IslandHaptics(performer: performer, minimumInterval: 0.035, now: { clock })
            haptics.play(.levelChange)
            clock += 0.01; haptics.play(.levelChange)
            clock += 0.01; haptics.play(.alignment)
            clock += 0.01; haptics.play(nil)
            clock += 0.04; haptics.play(.levelChange)
            #expect(performer.played == [.levelChange, .alignment, .levelChange])
        }
    }
}
