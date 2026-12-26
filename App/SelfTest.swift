#if DEBUG
import SwiftUI

/// `-selftest <folder> -robot 127.0.0.1:8800` presses every control, saves pictures of the screens
/// at iPhone size, writes result.txt and quits. Debug builds only.
@MainActor
enum SelfTest {
    static var folder: String? { UserDefaults.standard.string(forKey: "selftest") }

    static func run(_ robot: RobotModel) async {
        guard let folder else { return }
        var lines: [String] = []
        func check(_ ok: Bool, _ what: String) { lines.append((ok ? "ok   " : "FAIL ") + what) }
        func until(_ seconds: Double = 5, _ done: () -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(30)) }
            return done()
        }
        func shot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(700))
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first
            else { return check(false, "window for \(name)") }
            let format = UIGraphicsImageRendererFormat(); format.scale = 2
            let png = UIGraphicsImageRenderer(bounds: window.bounds, format: format).pngData { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try? png.write(to: URL(filePath: folder).appending(path: name + ".png"))
        }
        let address = UserDefaults.standard.string(forKey: "robot") ?? "127.0.0.1:8800"
        await shot("1-connect")

        robot.connect(address: "127.0.0.1:1")
        check(await until { robot.phase == .failed(.refused) }, "closed port is explained")
        await shot("2-closed-port")

        robot.connect(address: address)
        check(await until { robot.actions.count == 4 }, "connects and loads moves")
        robot.setEyes(4); robot.setLamp(.green)
        check(await until { robot.eyes == 4 && robot.lamp == .green }, "eyes and light")
        await shot("3-control")
        robot.walk(.forward, steps: 2)
        check(robot.walking == .forward, "walking starts")
        robot.walk(.left, steps: 1)
        check(robot.walking == .forward, "second walk waits")
        await shot("4-walking")
        robot.stop()
        check(robot.walking == nil && robot.activity == nil, "stop frees the controls at once")
        robot.walk(.right, steps: 1)
        try? await Task.sleep(for: .seconds(0.9)) // the stopped walk answers during this
        check(robot.walking == .right, "a late answer to the stopped walk changes nothing")
        check(await until { robot.walking == nil && robot.activity == nil }, "walk finishes")
        robot.say("Hello!")
        check(robot.isTalking, "talking starts")
        check(await until { !robot.isTalking }, "talking finishes")
        robot.play(robot.actions[0])
        check(robot.activity == "Wave", "move starts")
        check(await until { robot.activity == nil }, "move finishes")
        robot.setLamp(nil)
        check(await until { robot.lamp == nil }, "light off")
        check(robot.notice == nil, "no errors shown")
        robot.disconnect()
        check(robot.phase == .idle && robot.actions.isEmpty, "disconnect clears everything")
        robot.connectPractice()
        check(await until { robot.actions.count == 6 }, "practice robot")
        try? lines.joined(separator: "\n").write(toFile: folder + "/result.txt", atomically: true, encoding: .utf8)
        exit(lines.contains { $0.hasPrefix("FAIL") } ? 1 : 0)
    }
}
#endif
