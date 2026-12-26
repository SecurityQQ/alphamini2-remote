import Foundation

enum Direction: Int, CaseIterable, Sendable { case left = 1, right, forward, backward }

enum LampColor: Int, CaseIterable, Sendable { case red = 1, green = 2, white = 4 }

struct RobotAction: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

enum Command: Sendable, Equatable {
    case playAction(String)
    case move(Direction, steps: Int)
    case stopAction
    case say(String)
    case stopTalking
    case eyes(String)
    case mouthLamp(LampColor, breathing: Bool)
    case mouthLampOff
    case version
    case stopEverything
    case listActions

    var id: Int {
        switch self {
        case .playAction: 1
        case .move: 2
        case .stopAction: 3
        case .say, .stopTalking: 4
        case .eyes: 10
        case .mouthLamp: 11
        case .version: 16
        case .stopEverything: 20
        case .mouthLampOff: 22
        case .listActions: 33
        }
    }

    var body: Data {
        var w = ProtoWriter()
        switch self {
        case .playAction(let name): w.string(1, name)
        case .move(let direction, let steps): w.int(1, direction.rawValue); w.int(2, steps)
        case .say(let text): w.string(1, text); w.int(2, 1)
        case .eyes(let name): w.string(1, name)
        case .mouthLamp(let color, let breathing):
            w.int(1, breathing ? 1 : 0); w.int(2, color.rawValue)
            w.int(3, -1); w.int(4, 1000)
            if color == .white { for f in 5...7 { w.int(f, 255) } }
        case .stopAction, .stopTalking, .mouthLampOff, .version, .stopEverything, .listActions: break
        }
        return w.data
    }

    /// Walking and talking only answer once the robot has finished.
    var timeout: Double {
        switch self {
        case .playAction, .move, .say: 60
        default: 8
        }
    }
}

struct Reply: Sendable, Equatable {
    var ok = true
    var code = 0
    var version: String?
    var actions: [RobotAction] = []

    init(ok: Bool = true, code: Int = 0, version: String? = nil, actions: [RobotAction] = []) {
        self.ok = ok; self.code = code; self.version = version; self.actions = actions
    }

    init?(command: Command, body: Data) {
        guard let f = ProtoFields(body) else { return nil }
        switch command {
        case .version:
            self.init(ok: f.bool(2), code: f.int(3), version: f.string(1))
        case .listActions:
            self.init(ok: f.bool(2), code: f.int(3), actions: f.list(1).compactMap {
                guard let a = ProtoFields($0), !a.string(1).isEmpty else { return nil }
                let name = [a.string(3), a.string(2), a.string(1)].first { !$0.isEmpty }!
                return RobotAction(id: a.string(1), name: name)
            })
        default:
            self.init(ok: f.bool(1), code: f.int(2))
        }
    }
}
