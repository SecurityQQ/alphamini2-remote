// Command-line checks of the connection code against tools/fake_robot.py. Run with tools/check.sh
import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }
func error(_ work: () async throws -> Void) async -> RobotError? {
    do { try await work(); return nil } catch { return error as? RobotError }
}
let port = Int(CommandLine.arguments[1])!

for id in [0, 1, 1_000_000] {
    let e = Envelope(id: "\(id)", target: -1, command: 33, body: Data([1, 2, 3]))
    check(Envelope(text: e.text) == e, "envelope round trip \(id)")
}
check(Envelope(text: "not base64 &") == nil, "junk text is rejected")
check(ProtoFields(Data([0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F, 1])) == nil, "oversized length is rejected")
check(ProtoFields(Data([0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01])) == nil, "huge length is rejected")
check(ProtoFields(Data([0x80])) == nil, "truncated number is rejected")
check(Reply(command: .move(.left, steps: 1), body: Data())?.ok == false, "empty result means not done")

let link = WebSocketLink(host: "127.0.0.1", port: port)
try await link.connect()
check(try await link.send(.version) == Reply(version: "stand-in"), "version")
let list = try await link.send(.listActions)
check(list.actions.map(\.name) == ["Wave", "Nod", "Bow", "Stretch"], "action list")
for c: Command in [.playAction("001"), .move(.left, steps: 1), .move(.right, steps: 2), .move(.forward, steps: 3),
                   .move(.backward, steps: 4), .stopAction, .say("Привет, Alex 👋"), .stopTalking, .eyes("codemao3"),
                   .mouthLamp(.white, breathing: true), .mouthLamp(.red, breathing: false), .mouthLampOff, .stopEverything] {
    check(try await link.send(c) == Reply(), "\(c)")
}
async let slow = link.send(.say("one"))
async let quick = link.send(.stopEverything)
check(try await (slow, quick) == (Reply(), Reply()), "two commands at once")
link.close()
check(await error { _ = try await link.send(.version) } == .dropped, "sending after close fails")
check(await error { try await WebSocketLink(host: "127.0.0.1", port: 1).connect() } == .refused, "closed port is reported as closed")
let start = Date()
check(await error { try await WebSocketLink(host: "192.0.2.1", port: port).connect() } == .unreachable, "no such robot")
check(Date().timeIntervalSince(start) < 9, "gives up in time")
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
