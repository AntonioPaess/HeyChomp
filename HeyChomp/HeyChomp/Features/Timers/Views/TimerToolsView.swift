import SwiftUI

struct DurationRuler: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var compact = false
    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var labels: [Int] { compact ? (range.upperBound == 60 ? [5, 25, 60] : [1, 60, 120, 180]) : range.upperBound == 60 ? [5, 15, 25, 35, 45, 60] : [1, 30, 60, 90, 120, 150, 180] }
    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geometry in
                ForEach(labels, id: \.self) { minute in
                    Text("\(minute)").font(.caption.weight(.medium)).foregroundStyle(CompanionStyle.muted)
                        .position(x: min(geometry.size.width - 10, max(10, geometry.size.width * (Double(minute) - range.lowerBound) / (range.upperBound - range.lowerBound))), y: 8)
                }
            }.frame(height: 16)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(0..<41) { index in
                            Capsule().fill(Double(index) / 40 <= fraction ? CompanionStyle.accent : CompanionStyle.accent.opacity(0.2))
                                .frame(width: 3, height: index.isMultiple(of: 5) ? 40 : 32).frame(maxWidth: .infinity)
                        }
                    }
                    Image(systemName: "triangle.fill").font(.system(size: 10)).foregroundStyle(CompanionStyle.accentInk)
                        .offset(x: max(0, (geometry.size.width - 10) * fraction), y: 30)
                }.frame(height: 44).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                        let position = min(1, max(0, event.location.x / max(1, geometry.size.width)))
                        let snapped = min(range.upperBound, max(range.lowerBound, ((range.lowerBound + position * (range.upperBound - range.lowerBound)) / step).rounded() * step))
                        // The tick follows the snap, so the hand feels each step and each labelled minute.
                        let feedback = IslandHaptics.rulerPattern(from: value, to: snapped, range: range, marks: labels.map(Double.init))
                        value = snapped
                        IslandHaptics.shared.play(feedback)
                    })
            }.frame(height: 56)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Duration in minutes").accessibilityValue("\(Int(value)) minutes")
            .accessibilityAdjustableAction { direction in
                switch direction { case .increment: value = min(range.upperBound, value + step); case .decrement: value = max(range.lowerBound, value - step); @unknown default: break }
            }
    }
}
