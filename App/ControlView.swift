import SwiftUI

struct ControlView: View {
    @Environment(RobotModel.self) private var robot

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)], spacing: 16) {
                    WalkCard()
                    TalkCard()
                    FaceCard()
                    if !robot.actions.isEmpty { ActionsCard() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            Button { robot.stop() } label: {
                Label("Stop", systemImage: "stop.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
            .keyboardShortcut(.escape, modifiers: [])
            .frame(maxWidth: 440)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            HStack {
                Label(robot.robotName, systemImage: robot.isPractice ? "sparkles" : "wifi")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button("Disconnect") { robot.disconnect() }.font(.subheadline)
            }
            RobotFace(look: robot.eyes, lamp: robot.lamp, talking: robot.isTalking).frame(width: 170)
            Text(robot.notice ?? robot.activity ?? "Ready")
                .font(.callout)
                .foregroundStyle(robot.notice == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                .lineLimit(2).multilineTextAlignment(.center)
                .frame(minHeight: 40)
                .contentTransition(.opacity)
                .animation(.default, value: robot.activity)
        }
        .padding(.top, 12)
    }
}

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }
}

private struct WalkCard: View {
    @Environment(RobotModel.self) private var robot
    @State private var steps = 1

    var body: some View {
        Card(title: "Walk") {
            VStack(spacing: 10) {
                pad(.forward, "arrow.up", "Forward")
                HStack(spacing: 10) {
                    pad(.left, "arrow.left", "Left")
                    pad(.backward, "arrow.down", "Back")
                    pad(.right, "arrow.right", "Right")
                }
            }
            .frame(maxWidth: .infinity)
            Stepper("\(steps) \(steps == 1 ? "step" : "steps") at a time", value: $steps, in: 1...5)
                .font(.subheadline)
        }
    }

    private func pad(_ direction: Direction, _ icon: String, _ label: String) -> some View {
        let active = robot.walking == direction
        return Button { robot.walk(direction, steps: steps) } label: {
            Image(systemName: icon).font(.title2.weight(.semibold))
                .frame(width: 84, height: 64)
                .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                .background(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.14)), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(robot.walking != nil)
        .accessibilityLabel(label)
    }
}

private struct TalkCard: View {
    @Environment(RobotModel.self) private var robot
    @State private var text = ""

    var body: some View {
        Card(title: "Talk") {
            HStack(spacing: 10) {
                TextField("Type something to say", text: $text)
                    .submitLabel(.send).onSubmit(send)
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(Color(.tertiarySystemFill), in: .capsule)
                Button(action: send) { Image(systemName: "arrow.up").font(.headline).frame(width: 30, height: 30) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Say it")
            }
            HStack {
                ForEach(["Hello!", "How are you?", "Let's play"], id: \.self) { phrase in
                    Button(phrase) { robot.say(phrase) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .lineLimit(1).font(.subheadline)
                }
            }
        }
    }

    private func send() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        robot.say(text)
        text = ""
    }
}

private struct FaceCard: View {
    @Environment(RobotModel.self) private var robot

    var body: some View {
        Card(title: "Eyes and light") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(1...10, id: \.self) { n in
                    Button { robot.setEyes(n) } label: {
                        Text("\(n)").font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(robot.eyes == n ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background(robot.eyes == n ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)),
                                        in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Eye look \(n)")
                }
            }
            HStack(spacing: 14) {
                Text("Mouth light").font(.subheadline)
                Spacer()
                ForEach(LampColor.allCases, id: \.self) { color in
                    dot(color.color, on: robot.lamp == color, color.name) { robot.setLamp(color) }
                }
                Button { robot.setLamp(nil) } label: { Image(systemName: "lightbulb.slash").frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Light off")
            }
        }
    }

    private func dot(_ color: Color, on: Bool, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle().fill(color).overlay(Circle().stroke(.gray.opacity(0.4)))
                .frame(width: 28, height: 28).padding(5)
                .overlay(Circle().stroke(on ? Color.teal : .clear, lineWidth: 3))
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("\(name) light")
    }
}

private struct ActionsCard: View {
    @Environment(RobotModel.self) private var robot

    var body: some View {
        Card(title: "Moves") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(robot.actions) { action in
                    Button { robot.play(action) } label: {
                        Text(action.name).font(.subheadline.weight(.medium)).lineLimit(2)
                            .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 6)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension LampColor {
    var color: Color { switch self { case .red: .red; case .green: .green; case .white: .white } }
    var name: String { switch self { case .red: "Red"; case .green: "Green"; case .white: "White" } }
}
