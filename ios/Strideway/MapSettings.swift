import SwiftUI

enum BaseMap: String, CaseIterable {
    case standard = "Standar", osm = "OSM", satellite = "Satelit", hybrid = "Hybrid", topo = "Topo"
    case streets = "Mapbox Streets", outdoors = "Mapbox Outdoors", mapboxSatellite = "Mapbox Satelit"

    var mapboxStyle: String? {
        switch self {
        case .streets: "streets-v12"
        case .outdoors: "outdoors-v12"
        case .mapboxSatellite: "satellite-streets-v12"
        default: nil
        }
    }

    enum Style: Equatable {
        case url(URL)
        case json(String)
    }

    func style(token: String?) -> Style {
        if let id = mapboxStyle, let token, MapboxAccess.isPublicToken(token) {
            // The token alphabet excludes quotes, escapes, and URL query delimiters.
            return .json("""
                {"version":8,"sources":{"stride-mapbox":{"type":"raster","tileSize":512,"maxzoom":22,
                "tiles":["https://api.mapbox.com/styles/v1/mapbox/\(id)/tiles/512/{z}/{x}/{y}@2x?access_token=\(token)"],
                "attribution":"<a href='https://www.mapbox.com/about/maps/'>© Mapbox</a> · <a href='https://www.openstreetmap.org/copyright'>© OpenStreetMap</a> · <a href='https://apps.mapbox.com/feedback/'>Improve this map</a>"}},
                "layers":[{"id":"basemap","type":"raster","source":"stride-mapbox"}]}
                """)
        }
        if mapboxStyle == nil, self != .standard,
           let url = Bundle.main.url(forResource: "Map" + rawValue, withExtension: "json") {
            return .url(url)
        }
        return .url(URL(string: "https://tiles.openfreemap.org/styles/liberty")!)
    }
}

@Observable final class MapboxAccess {
    private(set) var token: String?
    private(set) var error: String?

    init() { reload() }

    static func isPublicToken(_ value: String) -> Bool {
        value.hasPrefix("pk.") && value.count > 3 && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0)
        }
    }

    func reload() {
        do {
            token = try KeychainCredential.mapbox.read()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func save(_ value: String?) throws {
        let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cleaned, !Self.isPublicToken(cleaned) { throw StrideError("Gunakan token publik Mapbox yang berawalan pk.") }
        try KeychainCredential.mapbox.set(cleaned)
        token = cleaned
        error = nil
    }
}

struct BaseMapOptions: View {
    @AppStorage("map.base") private var base = BaseMap.standard
    @Environment(MapboxAccess.self) private var access

    var body: some View {
        Section("Peta dasar") {
            ForEach(BaseMap.allCases, id: \.self) { option in
                let locked = option.mapboxStyle != nil && access.token == nil
                Button { base = option } label: {
                    HStack {
                        Text(option.rawValue)
                        Spacer()
                        if locked { Image(systemName: "lock").accessibilityLabel("Memerlukan token Mapbox") }
                        else if option == base { Image(systemName: "checkmark").accessibilityLabel("Dipilih") }
                    }
                }.disabled(locked)
            }
        }
    }
}

struct MapSettings: View {
    @Environment(MapboxAccess.self) private var access
    @AppStorage("map.base") private var base = BaseMap.standard
    @State private var input = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("Mapbox") {
                Text(access.token == nil ? "Belum ada token Mapbox." : "Token Mapbox tersimpan.")
                Link("Buat token publik Mapbox", destination: URL(string: "https://account.mapbox.com/access-tokens/")!)
                Text("Saat gaya Mapbox dipilih, Mapbox menerima permintaan ubin untuk area yang ditampilkan. Pemakaian mengikuti kuota dan tarif akun Anda.")
                SecureField(access.token == nil ? "Token publik (pk.)" : "Ganti token publik (pk.)", text: $input)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("Simpan token") {
                    do {
                        try access.save(input)
                        input = ""
                        message = "Token tersimpan. Pilih gaya peta di bawah."
                    } catch { message = error.localizedDescription }
                }.disabled(input.isEmpty)
                if access.token != nil {
                    Button("Hapus token", role: .destructive) {
                        do {
                            try access.save(nil)
                            if base.mapboxStyle != nil { base = .standard }
                            input = ""
                            message = "Token dihapus."
                        } catch { message = error.localizedDescription }
                    }
                }
                if let status = message ?? access.error { Text(status).font(.footnote) }
            }
            BaseMapOptions()
        }.navigationTitle("Pengaturan peta")
    }
}
