import Foundation
import Network

/// How the app reaches a robot. Screens only know this, so a USB-installed bridge can be added
/// later as another link without touching the interface.
protocol RobotLink: AnyObject, Sendable {
    func connect() async throws
    func send(_ command: Command) async throws -> Reply
    func close()
    /// Called once if the link drops by itself.
    func onClose(_ handler: @escaping @Sendable (RobotError) -> Void)
}

enum RobotError: LocalizedError, Equatable {
    case refused, unreachable, permission, timedOut, unsupported, dropped, badReply
    case failed(code: Int)

    var errorDescription: String? {
        switch self {
        case .refused: "The robot is on this Wi-Fi, but its control port is closed."
        case .unreachable: "Can't reach the robot. Check that it's on and on the same Wi-Fi."
        case .permission: "Allow Local Network for this app in Settings, then try again."
        case .timedOut: "The robot didn't answer in time."
        case .unsupported: "This robot doesn't support that."
        case .dropped: "The connection to the robot was lost."
        case .badReply: "The robot sent an answer this app can't read."
        case .failed(let code): "The robot couldn't do that (code \(code))."
        }
    }
}

/// UBTECH's SDK protocol over a WebSocket.
final class WebSocketLink: RobotLink, @unchecked Sendable {
    private struct Waiter { let command: Command; let resume: (Result<Reply, Error>) -> Void }

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "robot.link")
    private let connection: NWConnection
    private var waiters: [String: Waiter] = [:]
    private var nextID = 1
    private var opening: ((Result<Void, Error>) -> Void)?
    private var closeHandler: (@Sendable (RobotError) -> Void)?
    private var ended = false

    init(host: String, port: Int = 8800) {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 6
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        let parameters = NWParameters(tls: nil, tcp: tcp)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let literal = host.contains(":") ? "[\(host)]" : host
        let url = URL(string: "ws://\(literal):\(port)") ?? URL(string: "ws://invalid.local:\(port)")!
        connection = NWConnection(to: .url(url), using: parameters)
    }

    func onClose(_ handler: @escaping @Sendable (RobotError) -> Void) {
        queue.async { self.closeHandler = handler }
    }

    func connect() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async {
                guard !self.ended else { return c.resume(throwing: RobotError.dropped) }
                self.opening = { c.resume(with: $0) }
                self.connection.stateUpdateHandler = { [weak self] in self?.stateChanged($0) }
                self.connection.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + 7) { [weak self] in
                    if self?.opening != nil { self?.end(.unreachable) }
                }
            }
        }
    }

    func send(_ command: Command) async throws -> Reply {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Reply, Error>) in
            queue.async {
                guard !self.ended else { return c.resume(throwing: RobotError.dropped) }
                let id = String(self.nextID)
                self.nextID += 1
                self.waiters[id] = Waiter(command: command) { c.resume(with: $0) }
                self.queue.asyncAfter(deadline: .now() + command.timeout) { [weak self] in
                    self?.finish(id, .failure(RobotError.timedOut))
                }
                let text = Envelope(id: id, command: command.id, body: command.body).text
                let context = NWConnection.ContentContext(
                    identifier: "command", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
                self.connection.send(content: Data(text.utf8), contentContext: context,
                                     completion: .contentProcessed { [weak self] error in
                    if error != nil { self?.finish(id, .failure(RobotError.dropped)) }
                })
            }
        }
    }

    func close() {
        queue.async { self.closeHandler = nil; self.end(.dropped) }
    }

    private func finish(_ id: String, _ result: Result<Reply, Error>) {
        waiters.removeValue(forKey: id)?.resume(result)
    }

    private func stateChanged(_ state: NWConnection.State) {
        switch state {
        case .ready:
            let open = opening
            opening = nil
            open?(.success(()))
            receive()
        case .waiting(let error), .failed(let error): end(Self.explain(error))
        case .cancelled: end(.dropped)
        default: break
        }
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, !self.ended else { return }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if error != nil || meta?.opcode == .close || context == nil { return self.end(.dropped) }
            if let data, let reply = Envelope(text: String(decoding: data, as: UTF8.self)),
               let waiter = self.waiters[reply.id] { // ids are never reused
                if reply.target == -1 {
                    self.finish(reply.id, .failure(RobotError.unsupported))
                } else if let parsed = Reply(command: waiter.command, body: reply.body) {
                    self.finish(reply.id, .success(parsed))
                } else {
                    self.finish(reply.id, .failure(RobotError.badReply))
                }
            }
            self.receive()
        }
    }

    private func end(_ error: RobotError) {
        guard !ended else { return }
        ended = true
        let open = opening
        let pending = waiters
        opening = nil
        waiters = [:]
        connection.cancel()
        open?(.failure(error))
        pending.values.forEach { $0.resume(.failure(error)) }
        if open == nil { closeHandler?(error) }
        closeHandler = nil
    }

    private static func explain(_ error: NWError) -> RobotError {
        switch error {
        case .posix(.ECONNREFUSED): .refused
        case .posix(.EPERM), .posix(.EACCES): .permission
        case .dns(let code) where code == -65570: .permission // kDNSServiceErr_PolicyDenied
        default: .unreachable
        }
    }
}

/// A pretend robot inside the app, for trying the interface with no hardware.
final class PracticeLink: RobotLink, Sendable {
    func connect() async throws { try await Task.sleep(for: .milliseconds(500)) }

    func send(_ command: Command) async throws -> Reply {
        let seconds: Double = switch command {
        case .move(_, let steps): 0.6 * Double(steps)
        case .say(let text): min(6, 0.8 + Double(text.count) * 0.05)
        case .playAction: 1.8
        default: 0.15
        }
        try await Task.sleep(for: .seconds(seconds))
        switch command {
        case .version: return Reply(version: "practice")
        case .listActions:
            return Reply(actions: ["Wave", "Nod", "Bow", "Stretch", "Hug", "Raise hands"].enumerated()
                .map { RobotAction(id: "practice\($0.offset)", name: $0.element) })
        default: return Reply()
        }
    }
    func close() {}
    func onClose(_ handler: @escaping @Sendable (RobotError) -> Void) {}
}
