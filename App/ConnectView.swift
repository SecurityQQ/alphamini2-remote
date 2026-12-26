import SwiftUI

struct ConnectView: View {
    @Environment(RobotModel.self) private var robot
    @State private var finder = RobotFinder()
    @State private var typing = false
    @State private var address = ""

    private var connecting: Bool { robot.phase == .connecting }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                RobotFace(look: 0, lamp: nil, talking: false)
                    .frame(width: 180)
                    .padding(.top, 48)

                VStack(spacing: 8) {
                    Text(title).font(.largeTitle.bold())
                    Text(subtitle).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                if case .failed(let error) = robot.phase {
                    Label(message(for: error), systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 16))
                }

                VStack(spacing: 12) {
                    ForEach(finder.robots) { found in
                        Button { robot.connect(to: found) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "wifi").font(.title3).foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(found.name).font(.headline)
                                    Text(found.host).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Connect").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                            }
                            .padding()
                            .background(.background.secondary, in: .rect(cornerRadius: 18))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    Button("Try a practice robot") { robot.connectPractice() }
                        .buttonStyle(.bordered).controlSize(.large)
                        .padding(.top, 8)
                    Button("Enter an address") { typing = true }.font(.subheadline)
                }
                .disabled(connecting)
                .opacity(connecting ? 0.4 : 1)

                if connecting {
                    ProgressView()
                    Button("Cancel", role: .cancel) { robot.disconnect() }
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            #if DEBUG
            if SelfTest.folder != nil { return }
            #endif
            finder.start()
        }
        .onDisappear { finder.stop() }
        .alert("Robot address", isPresented: $typing) {
            TextField("192.168.1.20", text: $address).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Connect") { robot.connect(address: address) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var title: String {
        if connecting { return "Connecting…" }
        return finder.robots.isEmpty ? "Looking for your robot" : "Found your robot"
    }
    private var subtitle: String {
        if connecting { return robot.robotName }
        return finder.robots.isEmpty ? "Turn it on and keep it on the same Wi-Fi as this device."
            : "Put it on the floor, with some space around it."
    }
    private func message(for error: RobotError) -> String {
        error == .refused
            ? "\(robot.robotName) is on this Wi-Fi, but its control port is closed. This model may need its remote control turned on first."
            : error.localizedDescription
    }
}
