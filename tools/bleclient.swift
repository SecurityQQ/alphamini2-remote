import CoreBluetooth

guard let serial = ProcessInfo.processInfo.environment["ROBOT_SERIAL"] else {
    fatalError("ROBOT_SERIAL is not set; run `set -a; source .env; set +a` first")
}
let target = "GLOWK_" + serial
let WRITE = CBUUID(string: "D2F9FF26-AD08-4BD3-8436-9B8F33BDEA76")
let NOTIFY = CBUUID(string: "7E0DFFA2-C44F-48AC-A39E-3FCE46D9AABB")

// exact handshake chunks captured from the app
let HANDSHAKE: [[UInt8]] = [
    [0xfb,0xbf,0x01,0x00,0x26,0x0a,0x06,0x08,0x00,0x10,0x01,0x20, 0x3d,0xa0,0x00,0x01],
    [0x01,0x12,0x16,0x0a,0x02,0x7a,0x68,0x12,0x07,0x76,0x32,0x2e, 0x3d,0xa0,0x00,0x02],
    [0x32,0x2e,0x31,0x31,0x18,0xf2,0x09,0x22,0x02,0x43,0x4e,0x28, 0x3d,0xa0,0x00,0x03],
    [0x01,0x01,0xed, 0x3d,0xa0,0x00,0x04],
]

final class Client: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var central: CBCentralManager!
    var p: CBPeripheral?
    var w: CBCharacteristic?
    var buffer = [UInt8]()

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn { c.scanForPeripherals(withServices: nil, options: nil) }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData d: [String: Any], rssi: NSNumber) {
        let n = (d[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        if n == target { print("found"); c.stopScan(); self.p = p; p.delegate = self; c.connect(p) }
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        print("connected"); p.discoverServices(nil)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] { p.discoverCharacteristics(nil, for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            if ch.uuid == WRITE { w = ch }
            if ch.uuid == NOTIFY { p.setNotifyValue(true, for: ch); print("notify on") }
        }
        if w != nil { sendHandshake() }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let v = ch.value else { return }
        let hex = v.map { String(format: "%02x", $0) }.joined()
        print("<<< \(hex)")
        buffer.append(contentsOf: v.dropLast(4))
        if buffer.count >= 5, buffer[0] == 0xfb, buffer[1] == 0xbf {
            let len = Int(buffer[3]) << 8 | Int(buffer[4])
            if buffer.count >= 5 + len {
                let frame = Array(buffer[0..<(5+len)])
                let txt = frame.map { (32...126).contains($0) ? String(UnicodeScalar($0)) : "." }.joined()
                print("=== FRAME (\(frame.count)B): \(txt)")
                buffer.removeFirst(5+len)
            }
        }
    }
    func sendHandshake() {
        var delay = 1.0
        for chunk in HANDSHAKE {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                self.p?.writeValue(Data(chunk), for: self.w!, type: .withResponse)
            }
            delay += 0.15
        }
        print("handshake sent")
    }
}

let client = Client()
client.central = CBCentralManager(delegate: client, queue: nil)
RunLoop.main.run(until: Date().addingTimeInterval(25))
