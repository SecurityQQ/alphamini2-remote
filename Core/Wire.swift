import Foundation

/// The few pieces of protobuf the robot's protocol needs, so the app has no dependencies.
struct ProtoWriter {
    private(set) var data = Data()

    private mutating func varint(_ value: UInt64) {
        var v = value
        while v > 0x7F { data.append(UInt8(v & 0x7F) | 0x80); v >>= 7 }
        data.append(UInt8(v))
    }
    /// Zero and empty values are left out, as proto3 does.
    mutating func int(_ field: Int, _ value: Int) {
        guard value != 0 else { return }
        varint(UInt64(field << 3)); varint(UInt64(bitPattern: Int64(value)))
    }
    mutating func bytes(_ field: Int, _ value: Data) {
        guard !value.isEmpty else { return }
        varint(UInt64(field << 3 | 2)); varint(UInt64(value.count)); data.append(value)
    }
    mutating func string(_ field: Int, _ value: String) { bytes(field, Data(value.utf8)) }
}

struct ProtoFields {
    private var ints: [Int: Int] = [:]
    private var blobs: [Int: [Data]] = [:]

    init?(_ data: Data) {
        let b = [UInt8](data)
        var i = 0
        func varint() -> UInt64? {
            var out: UInt64 = 0, shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let byte = b[i]; i += 1
                out |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return out }
                shift += 7
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else { return nil }
            let field = Int(truncatingIfNeeded: key >> 3)
            switch key & 7 {
            case 0:
                guard let v = varint() else { return nil }
                ints[field] = Int(Int64(bitPattern: v))
            case 1: i += 8
            case 2:
                guard let n = varint(), n <= UInt64(b.count - i) else { return nil }
                blobs[field, default: []].append(Data(b[i..<i + Int(n)])); i += Int(n)
            case 5: i += 4
            default: return nil
            }
            guard i <= b.count else { return nil }
        }
    }
    func int(_ f: Int) -> Int { ints[f] ?? 0 }
    func bool(_ f: Int) -> Bool { int(f) != 0 }
    func data(_ f: Int) -> Data { blobs[f]?.last ?? Data() }
    func string(_ f: Int) -> String { String(decoding: data(f), as: UTF8.self) }
    func list(_ f: Int) -> [Data] { blobs[f] ?? [] }
}

/// One message on the wire: `base64(Message{header{id, target, command}, body}) + "&"`.
struct Envelope: Equatable {
    var id: String
    var target = 0
    var command: Int
    var body = Data()

    var text: String {
        var header = ProtoWriter()
        header.string(1, id); header.int(2, target); header.int(3, command)
        var message = ProtoWriter()
        message.bytes(1, header.data); message.bytes(2, body)
        return message.data.base64EncodedString() + "&"
    }

    init(id: String, target: Int = 0, command: Int, body: Data = Data()) {
        self.id = id; self.target = target; self.command = command; self.body = body
    }

    init?(text: String) {
        let trimmed = text.hasSuffix("&") ? String(text.dropLast()) : text
        guard let raw = Data(base64Encoded: trimmed), let message = ProtoFields(raw),
              let header = ProtoFields(message.data(1)) else { return nil }
        self.init(id: header.string(1), target: header.int(2), command: header.int(3), body: message.data(2))
    }
}
