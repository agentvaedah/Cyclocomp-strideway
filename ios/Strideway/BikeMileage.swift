import Foundation

struct BikeMileage {
    let start: Date
    let meters: Double
}

enum BikePartKind: String, CaseIterable, Identifiable {
    case shifter, crankset, bottomBracket, pedal, chain, cassette, rearDerailleur, frontDerailleur
    case pulley, hub, rims, spokes, tires, brakes, brakeLevers

    var id: Self { self }
    var defaults: (label: String, interval: Double) {
        switch self {
        case .shifter: ("Shifter", 10_000)
        case .crankset: ("Crankset", 15_000)
        case .bottomBracket: ("Bottom bracket", 8_000)
        case .pedal: ("Pedal", 10_000)
        case .chain: ("Rantai", 3_000)
        case .cassette: ("Cassette / sprocket", 9_000)
        case .rearDerailleur: ("Rear derailleur", 10_000)
        case .frontDerailleur: ("Front derailleur", 10_000)
        case .pulley: ("Pulley wheels", 6_000)
        case .hub: ("Hub & freehub", 8_000)
        case .rims: ("Velg", 15_000)
        case .spokes: ("Jari-jari", 10_000)
        case .tires: ("Ban luar & ban dalam", 4_000)
        case .brakes: ("Kaliper rem / disc rotor", 2_000)
        case .brakeLevers: ("Tuas rem", 15_000)
        }
    }
}

enum BikeMaintenance: String, Identifiable {
    case service, replacement
    var id: Self { self }
    var label: String { self == .service ? "Servis" : "Ganti baru" }
}

struct BikeWear {
    let lifetimeKm: Double
    let sinceServiceKm: Double
    let intervalKm: Double
    var remainingKm: Double { intervalKm - sinceServiceKm }
    var fraction: Double { intervalKm > 0 ? sinceServiceKm / intervalKm : 0 }
    var status: String {
        if fraction >= 1 { return "Waktunya servis" }
        if fraction >= 0.85 { return "Segera servis" }
        return "Terawat"
    }

    init(installed: Date, initialKm: Double, intervalKm: Double, lastReplacement: Date?,
         lastService: Date?, rides: [BikeMileage]) {
        let lifeStart = max(installed, lastReplacement ?? installed)
        let serviceStart = max(lifeStart, lastService ?? lifeStart)
        var total = lastReplacement == nil ? initialKm : 0, service = 0.0
        for ride in rides where ride.start >= lifeStart && ride.meters.isFinite && ride.meters > 0 {
            total += ride.meters / 1000
            if ride.start >= serviceStart { service += ride.meters / 1000 }
        }
        lifetimeKm = total
        sinceServiceKm = service
        self.intervalKm = intervalKm
    }
}
