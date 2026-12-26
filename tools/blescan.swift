import CoreBluetooth

final class Scanner: NSObject, CBCentralManagerDelegate {
    var seen = Set<String>()
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        print("state=\(central.state.rawValue)")
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData d: [String: Any], rssi RSSI: NSNumber) {
        let name = (d[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let svc = (d[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let key = p.identifier.uuidString
        guard !seen.contains(key) else { return }
        seen.insert(key)
        print("BLE | \(name.isEmpty ? "<no name>" : name) | rssi=\(RSSI) | services=\(svc.joined(separator: ","))")
    }
}

let scanner = Scanner()
let manager = CBCentralManager(delegate: scanner, queue: nil)
RunLoop.main.run(until: Date().addingTimeInterval(14))
