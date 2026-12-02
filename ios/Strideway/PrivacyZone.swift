import MapKit
import SwiftUI

struct PrivacyZone: Codable {
    var latitude: Double
    var longitude: Double
    var radius: Double

    func trim(_ samples: [GeoSample]) -> [GeoSample] {
        let center = GeoSample(latitude: latitude, longitude: longitude)
        var previous: GeoSample?, section = 0
        return samples.compactMap { sample in
            guard center.meters(to: sample) > radius else { previous = nil; return nil }
            if let last = previous, last.segment == sample.segment {
                if crosses(from: last, to: sample) { section += 1 }
            } else { section += 1 }
            previous = sample
            var copy = sample; copy.segment = section
            return copy
        }
    }

    private func crosses(from a: GeoSample, to b: GeoSample) -> Bool {
        let start = MKMapPoint(a.coordinate), end = MKMapPoint(b.coordinate)
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        let width = MKMapRect.world.size.width
        func wrapped(_ delta: Double) -> Double { delta - (delta / width).rounded() * width }
        let dx = wrapped(end.x - start.x), dy = end.y - start.y
        let cx = wrapped(center.x - start.x), cy = center.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return false }
        let t = min(1, max(0, (cx * dx + cy * dy) / lengthSquared))
        return hypot(cx - t * dx, cy - t * dy) * MKMetersPerMapPointAtLatitude(latitude) <= radius
    }

    static func decode(_ data: Data) -> Self? { try? JSONDecoder().decode(Self.self,from:data) }
}

struct PrivacySettings: View {
    @AppStorage("privacy.zone") private var stored = Data()
    @State private var enabled = false
    @State private var center: CLLocationCoordinate2D?
    @State private var radius = 500.0
    @State private var camera = MapCameraPosition.region(.init(center:.init(latitude:-6.2,longitude:106.8456), latitudinalMeters:5000,longitudinalMeters:5000))
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Toggle("Aktifkan", isOn: $enabled)
            Text("Titik di dalam lingkaran disembunyikan dari feed, detail, heatmap pribadi, serta ekspor aktivitas.")
            Text("Radius " + String(Int(radius)) + " m")
            Slider(value:$radius, in:200...1000,step:50)
            MapReader { reader in
                Map(position:$camera) {
                    if let center { MapCircle(center:center,radius:radius).foregroundStyle(Color.signal.opacity(0.25)) }
                }.simultaneousGesture(SpatialTapGesture().onEnded { tap in
                    center = reader.convert(tap.location,from:.local)
                })
            }.frame(height:285)
            Text("Ketuk peta untuk menentukan pusat.")
            Button("Simpan") {
                if enabled, let center {
                    guard let data = try? JSONEncoder().encode(PrivacyZone(latitude:center.latitude,longitude:center.longitude,radius:radius)) else { return }
                    stored = data
                } else { stored = Data() }
                dismiss()
            }.disabled(enabled && center == nil)
        }.navigationTitle("Privacy Zone").onAppear {
            if let zone = PrivacyZone.decode(stored) {
                let coordinate = CLLocationCoordinate2D(latitude:zone.latitude,longitude:zone.longitude)
                center = coordinate; radius = zone.radius; enabled = true
                camera = .region(.init(center:coordinate,latitudinalMeters:3500,longitudinalMeters:3500))
            }
        }
    }
}
