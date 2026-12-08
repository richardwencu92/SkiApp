import SwiftUI

struct SkiJoinSlider: View {
    let isJoining: Bool
    let onJoin: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var trackHeight = 64
    @State private var progress: CGFloat = 0
    @State private var launching = false

    private let thumbSize: CGFloat = 46
    private let inset: CGFloat = 6
    private let trackColor = PeakTheme.actionFill

    private var direction: CGFloat { layoutDirection == .leftToRight ? 1 : -1 }
    private var canJoin: Bool { isEnabled && !isJoining && !launching }

    var body: some View {
        GeometryReader { track in
            let travel = max(1, track.size.width - thumbSize - inset * 2)
            ZStack(alignment: .leading) {
                Rectangle().fill(trackColor)
                HStack {
                    if isJoining {
                        ProgressView().tint(.white)
                    } else {
                        Text("Slide to Join")
                            .font(PeakTheme.display(.headline, weight: .bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                            .opacity(1 - progress)
                    }
                    Spacer(minLength: 6)
                    ramp
                }
                .foregroundStyle(.white)
                .padding(.leading, thumbSize + inset + 10)
                .padding(.trailing, 14)

                Image(systemName: "figure.skiing.downhill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(trackColor)
                    .scaleEffect(x: direction, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .background(.white, in: Rectangle())
                    .contentShape(Rectangle())
                    .offset(x: direction * progress * travel, y: reduceMotion ? 0 : -max(0, progress - 0.75) * 36)
                    .padding(.leading, inset)
                    .gesture(slideGesture(travel: travel))
                    .allowsHitTesting(canJoin)
            }
        }
        .frame(height: max(trackHeight, thumbSize + inset * 2))
        .opacity(isEnabled || isJoining ? 1 : 0.45)
        .accessibilityRepresentation {
            Button("Join Trip", action: onJoin)
                .disabled(!canJoin)
        }
    }

    private var ramp: some View {
        Path { path in
            path.move(to: CGPoint(x: 1, y: 15))
            path.addQuadCurve(to: CGPoint(x: 24, y: 2), control: CGPoint(x: 15, y: 15))
            path.addLine(to: CGPoint(x: 24, y: 15))
        }
        .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 26, height: 17)
        .scaleEffect(x: direction, y: 1)
    }

    private func slideGesture(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { drag in
                guard canJoin else { return }
                progress = min(1, max(0, direction * drag.translation.width / travel))
            }
            .onEnded { _ in
                guard canJoin, progress >= 0.85 else {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { progress = 0 }
                    return
                }

                launching = true
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    progress = 1
                } completion: {
                    progress = 0
                    launching = false
                    if isEnabled && !isJoining { onJoin() }
                }
            }
    }
}
