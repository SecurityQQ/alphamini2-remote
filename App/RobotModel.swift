import Foundation
import Observation

@MainActor @Observable
final class RobotModel {
    enum Phase: Equatable { case idle, connecting, connected, failed(RobotError) }

    private(set) var phase = Phase.idle
    private(set) var robotName = ""
    private(set) var isPractice = false
    private(set) var actions: [RobotAction] = []
    /// What the robot is doing now, shown under its face.
    private(set) var activity: String?
    var notice: String?
    private(set) var lamp: LampColor?
    private(set) var eyes = 0
    private(set) var walking: Direction?
    private(set) var isTalking = false

    @ObservationIgnored private var link: RobotLink?
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var activityID = 0
    @ObservationIgnored private var walkID = 0
    @ObservationIgnored private var talkID = 0

    var isConnected: Bool { phase == .connected }

    func connect(to robot: FoundRobot) { open(WebSocketLink(host: robot.host), name: robot.name, practice: false) }

    /// Accepts `192.168.1.20` or `192.168.1.20:8800`.
    func connect(address: String) {
        let parts = address.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard let host = parts.first else { return }
        let port = parts.count == 2 ? Int(parts[1]).flatMap { (1...65535).contains($0) ? $0 : nil } : 8800
        guard parts.count <= 2, let port else { notice = "That address doesn't look right."; return }
        open(WebSocketLink(host: String(host), port: port), name: String(host), practice: false)
    }

    func connectPractice() { open(PracticeLink(), name: "Practice robot", practice: true) }

    func disconnect() {
        session += 1
        link?.close()
        link = nil
        reset(.idle)
    }

    private func open(_ newLink: RobotLink, name: String, practice: Bool) {
        disconnect()
        let current = session
        link = newLink
        robotName = name
        isPractice = practice
        phase = .connecting
        newLink.onClose { [weak self] error in
            Task { @MainActor in
                guard let self, self.session == current else { return }
                self.link = nil
                self.reset(.failed(error))
            }
        }
        Task {
            do {
                try await newLink.connect()
                guard session == current else { return }
                phase = .connected
                if let list = try? await newLink.send(.listActions), session == current { actions = list.actions }
            } catch {
                guard session == current else { return }
                link = nil
                reset(.failed(error as? RobotError ?? .unreachable))
            }
        }
    }

    private func reset(_ newPhase: Phase) {
        phase = newPhase
        actions = []; activity = nil; notice = nil; lamp = nil; eyes = 0; walking = nil; isTalking = false
    }

    // MARK: Controls

    func walk(_ direction: Direction, steps: Int) {
        guard walking == nil else { return }
        walking = direction
        let label = switch direction {
        case .forward: "Walking forward"
        case .backward: "Walking back"
        case .left: "Going left"
        case .right: "Going right"
        }
        walkID += 1
        let mine = walkID
        run(.move(direction, steps: steps), label) { model, _ in
            if model.walkID == mine { model.walking = nil }
        }
    }

    func say(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isTalking = true
        talkID += 1
        let mine = talkID
        run(.say(text), "“\(text)”") { model, _ in
            if model.talkID == mine { model.isTalking = false }
        }
    }

    func play(_ action: RobotAction) { run(.playAction(action.id), action.name) }

    func setEyes(_ number: Int) {
        run(.eyes("codemao\(number)")) { if $1 { $0.eyes = number } }
    }

    func setLamp(_ color: LampColor?) {
        run(color.map { .mouthLamp($0, breathing: false) } ?? .mouthLampOff) { if $1 { $0.lamp = color } }
    }

    /// Always available while connected, even when another command hasn't answered yet.
    func stop() {
        activityID += 1
        activity = nil; walking = nil; isTalking = false
        run(.stopEverything)
        run(.stopTalking)
    }

    private func run(_ command: Command, _ label: String? = nil, then done: @escaping (RobotModel, Bool) -> Void = { _, _ in }) {
        guard let link, isConnected else { return }
        let current = session
        if label != nil { activityID += 1; activity = label }
        let mine = activityID
        notice = nil
        Task {
            var failure: RobotError?
            do {
                let reply = try await link.send(command)
                if !reply.ok { failure = .failed(code: reply.code) }
            } catch { failure = error as? RobotError ?? .dropped }
            guard session == current, isConnected else { return }
            // A command cut short by Stop or replaced by a newer one has nothing left to report.
            let replaced = label != nil && mine != activityID
            if !replaced {
                if label != nil { activity = nil }
                if let failure { notice = failure.localizedDescription }
            }
            done(self, failure == nil)
        }
    }
}
