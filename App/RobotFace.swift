import SwiftUI

/// A small drawing of the robot that mirrors what the app last told it to do.
struct RobotFace: View {
    let look: Int
    let lamp: LampColor?
    let talking: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var blinking = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Capsule().fill(.orange.gradient).frame(width: w * 0.1, height: w * 0.32).offset(x: side * w * 0.46)
                }
                RoundedRectangle(cornerRadius: w * 0.3, style: .continuous)
                    .fill(LinearGradient(colors: [.white, Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.88, height: w * 0.74)
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 6)
                HStack(spacing: w * 0.1) { eye(w); eye(w) }.offset(y: -w * 0.03)
                Capsule().fill(lamp?.color ?? Color(white: 0.6))
                    .shadow(color: lamp?.color ?? .clear, radius: 8)
                    .overlay(Capsule().stroke(.black.opacity(0.12)))
                    .frame(width: w * 0.16, height: talking ? w * 0.06 : w * 0.03)
                    .offset(y: w * 0.24)
                    .animation(talking && !still ? .easeInOut(duration: 0.18).repeatForever() : .default, value: talking)
            }
            .frame(width: w, height: geo.size.height)
        }
        .aspectRatio(1.15, contentMode: .fit)
        .accessibilityHidden(true)
        .task(id: still) {
            while !still, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.2))
                withAnimation(.easeInOut(duration: 0.09)) { blinking = true }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeInOut(duration: 0.09)) { blinking = false }
            }
        }
    }

    private func eye(_ w: Double) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.09))
            Circle().fill(Color(hue: look == 0 ? 0.5 : Double(look) / 10, saturation: 0.75, brightness: 1))
                .padding(w * 0.045)
            Circle().fill(.white).frame(width: w * 0.05).offset(x: w * 0.03, y: -w * 0.03)
        }
        .frame(width: w * 0.24, height: w * 0.24)
        .scaleEffect(y: blinking ? 0.08 : 1)
        .animation(.snappy, value: look)
    }
}
