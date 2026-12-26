import SwiftUI

@main
struct RobotRemoteApp: App {
    @State private var robot = RobotModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(robot)
                #if DEBUG
                .frame(width: SelfTest.folder == nil ? nil : 393, height: SelfTest.folder == nil ? nil : 852)
                #endif
                .task {
                    #if DEBUG
                    if SelfTest.folder != nil { await SelfTest.run(robot); return }
                    #endif
                    // For testing: launch with `-connect 127.0.0.1:8800` or `-connect practice`.
                    guard let target = UserDefaults.standard.string(forKey: "connect") else { return }
                    if target == "practice" { robot.connectPractice() } else { robot.connect(address: target) }
                }
        }
    }
}

struct RootView: View {
    @Environment(RobotModel.self) private var robot

    var body: some View {
        Group {
            if robot.isConnected { ControlView() } else { ConnectView() }
        }
        .animation(.snappy, value: robot.isConnected)
        .tint(.teal)
    }
}
