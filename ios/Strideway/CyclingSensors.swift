import CoreBluetooth
import SwiftUI

enum SportMeasurement {
    case heart(Int), power(Int), crank(UInt16,UInt16), temperature(Double), pressure(Double), humidity(Double)

    static func parse(_ characteristic: String, _ data: Data) -> Self? {
        let b = Array(data)
        func word(_ i: Int) -> UInt16? {
            guard b.indices.contains(i+1) else { return nil }
            return UInt16(b[i]) | UInt16(b[i+1]) << 8
        }
        switch characteristic {
        case "2A37":
            guard b.count >= 2 else { return nil }
            let hr = b[0] & 1 == 0 ? Int(b[1]) : word(1).map(Int.init)
            guard let hr, (25...250).contains(hr) else { return nil }
            return .heart(hr)
        case "2A63":
            guard let raw = word(2), Int16(bitPattern: raw) >= 0 else { return nil }
            return .power(Int(raw))
        case "2A5B":
            guard let flags = b.first, flags & 2 != 0 else { return nil }
            let i = flags & 1 != 0 ? 7 : 1
            guard let count = word(i), let instant = word(i+2) else { return nil }
            return .crank(count,instant)
        case "2A6E":
            guard let value = word(0), value != 0x8000 else { return nil }
            return .temperature(Double(Int16(bitPattern: value))/100)
        case "2A6D":
            guard let lo = word(0), let hi = word(2) else { return nil }
            return .pressure(Double(UInt32(lo) | UInt32(hi)<<16)/1000)
        case "2A6F":
            guard let value = word(0), value <= 10000 else { return nil }
            return .humidity(Double(value)/100)
        default: return nil
        }
    }
}

/// Start CoreBluetooth only after the athlete opens device discovery.
@Observable @MainActor
final class CyclingSensors: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    private let services = ["180D","1816","1818","181A"].map(CBUUID.init(string:))
    private let metrics = ["2A37","2A5B","2A63","2A6E","2A6D","2A6F"].map(CBUUID.init(string:))
    private var central: CBCentralManager?
    private(set) var devices: [CBPeripheral] = []
    private(set) var connections: Set<UUID> = []
    private(set) var scanning = false
    private var scanRequested = false
    private(set) var status = ""
    private struct Reading { let value: Double; let time: Date; let device: UUID }
    private var latest: [String: Reading] = [:]
    private var crank: [UUID: (count: UInt16, time: UInt16, changedAt: Date)] = [:]

    func value(_ metric: String, at date: Date) -> Double? {
        guard let reading = latest[metric], abs(date.timeIntervalSince(reading.time)) <= 12 else { return nil }
        return reading.value
    }
    func discover() {
        scanRequested = true
        if let central { centralManagerDidUpdateState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }
    func stopScan() { scanRequested = false; central?.stopScan(); scanning = false }
    func toggle(_ device: CBPeripheral) {
        if device.state == .disconnected { device.delegate = self; central?.connect(device); status = "Menghubungkan sensor…" }
        else { central?.cancelPeripheralConnection(device) }
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            scanning = false; connections.removeAll(); latest.removeAll(); crank.removeAll()
            status = central.state == .unauthorized ? "Izinkan Bluetooth di Pengaturan." : "Bluetooth belum tersedia."
            return
        }
        if scanRequested {
            central.scanForPeripherals(withServices: services); scanning = true; status = "Mencari sensor di sekitar…"
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if !devices.contains(where: { $0.identifier == peripheral.identifier }) { devices.append(peripheral) }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connections.insert(peripheral.identifier)
        status = "Terhubung · " + (peripheral.name ?? "Sensor")
        peripheral.discoverServices(services)
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        status = "Gagal menghubungkan sensor."
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connections.remove(peripheral.identifier); crank.removeValue(forKey: peripheral.identifier)
        latest = latest.filter { $0.value.device != peripheral.identifier }
        status = "Sensor terputus."
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { status = "Profil sensor gagal dibaca."; return }
        for service in peripheral.services ?? [] { peripheral.discoverCharacteristics(metrics, for: service) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] {
            if !characteristic.properties.intersection([.notify,.indicate]).isEmpty {
                peripheral.setNotifyValue(true, for: characteristic)
            }
            if characteristic.properties.contains(.read) { peripheral.readValue(for: characteristic) }
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value,
              let m = SportMeasurement.parse(characteristic.uuid.uuidString, data) else { return }
        let device = peripheral.identifier
        func put(_ key: String, _ value: Double) { latest[key] = Reading(value: value, time: .now, device: device) }
        switch m {
        case .heart(let x): put("hr", Double(x))
        case .power(let x): put("power", Double(x))
        case .temperature(let x): put("temp", x)
        case .pressure(let x): put("pressure", x)
        case .humidity(let x): put("humidity", x)
        case .crank(let count, let time):
            let now = Date.now
            let last = crank[device]
            if let last, count == last.count, time == last.time {
                if now.timeIntervalSince(last.changedAt) >= 3 { put("cadence", 0) }
                return
            }
            crank[device] = (count,time,now)
            guard let last, time != last.time else { return }
            let rpm = Double(count &- last.count) * 60 * 1024 / Double(time &- last.time)
            if rpm <= 255 { put("cadence", rpm.rounded()) }
        }
    }
}

struct DeviceSettings: View {
    @Environment(CyclingSensors.self) private var sensors
    var body: some View {
        List {
            Button(sensors.scanning ? "Hentikan pencarian" : "Cari sensor Bluetooth") {
                if sensors.scanning { sensors.stopScan() } else { sensors.discover() }
            }
            if !sensors.status.isEmpty { Text(sensors.status) }
            ForEach(sensors.devices, id: \.identifier) { device in
                Button { sensors.toggle(device) } label: {
                    LabeledContent(device.name ?? "Sensor Bluetooth", value: sensors.connections.contains(device.identifier) ? "Putuskan" : "Hubungkan")
                }
            }
            Text("Sensor HR, cadence, daya dan lingkungan dengan profil standar Bluetooth LE.").font(.footnote)
        }.navigationTitle("Perangkat").onDisappear { sensors.stopScan() }
    }
}
