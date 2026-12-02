import MapLibre
import SwiftUI

enum BaseMap: String, CaseIterable {
    case standard = "Standar", osm = "OSM", satellite = "Satelit", hybrid = "Hybrid", topo = "Topo"
    var url: URL {
        if self != .standard, let url = Bundle.main.url(forResource: "Map" + rawValue, withExtension: "json") { return url }
        return URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    }
}

struct MapFocus {
    let id = UUID()
    let points: [CLLocationCoordinate2D]
}

/// The Android base styles, attribution and third-party map layers use the same MapLibre renderer.
struct ExploreMap: UIViewRepresentable {
    let base: BaseMap
    let pitched: Bool
    let cycleLanes: Bool
    let showPOI: Bool
    let geometry: [TrackSegment]
    let revision: UUID
    let focus: MapFocus?
    let onTap: (CLLocationCoordinate2D) -> Void
    let onMove: (CLLocationCoordinate2D) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: base.url)
        map.delegate = context.coordinator
        map.setCenter(.init(latitude: -6.2, longitude: 106.8456), zoomLevel: 12, animated: false)
        map.compassViewPosition = .topRight
        map.compassViewMargins = CGPoint(x: 12, y: 105)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        for recognizer in map.gestureRecognizers ?? [] {
            if let double = recognizer as? UITapGestureRecognizer, double.numberOfTapsRequired > 1 { tap.require(toFail: double) }
        }
        map.addGestureRecognizer(tap)
        return map
    }
    func updateUIView(_ map: MLNMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if map.styleURL != base.url { map.styleURL = base.url }
        if c.pitch != pitched {
            c.pitch = pitched
            let camera = map.camera
            camera.pitch = pitched ? 60 : 0
            map.setCamera(camera, animated: true)
        }
        if c.revision != revision {
            c.revision = revision
            if let annotations = map.annotations { map.removeAnnotations(annotations) }
            for segment in geometry where segment.coordinates.count > 1 {
                let line = MLNPolyline(coordinates: segment.coordinates, count: UInt(segment.coordinates.count))
                map.addAnnotation(line)
            }
        }
        if let focus, c.focus != focus.id, let first = focus.points.first {
            c.focus = focus.id
            if focus.points.count == 1 {
                map.setCenter(first, zoomLevel: 15, animated: true)
            } else {
                map.setVisibleCoordinates(focus.points, count: UInt(focus.points.count),
                                          edgePadding: .init(top: 135, left: 44, bottom: 130, right: 55), animated: true)
            }
        }
        if let style = map.style, c.lastLanes != cycleLanes || c.lastPOI != showPOI { c.layers(style) }
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var parent: ExploreMap
        var focus, revision: UUID?
        var pitch: Bool?
        var lastLanes, lastPOI: Bool?
        init(parent: ExploreMap) { self.parent = parent }

        @objc func tap(_ sender: UITapGestureRecognizer) {
            guard let map = sender.view as? MLNMapView else { return }
            parent.onTap(map.convert(sender.location(in: map), toCoordinateFrom: map))
        }
        func mapView(_ map: MLNMapView, regionDidChangeAnimated animated: Bool) {
            DispatchQueue.main.async { [weak self] in self?.parent.onMove(map.centerCoordinate) }
        }
        func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) { layers(style) }
        func mapViewDidFailLoadingMap(_ map: MLNMapView, withError error: Error) {
            DispatchQueue.main.async { [weak self] in self?.parent.onError("Peta dasar tidak dapat dimuat. Periksa koneksi atau ganti lapisan.") }
        }
        func mapView(_ map: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor { UIColor(Color.signal) }
        func mapView(_ map: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat { 4 }

        func layers(_ style: MLNStyle) {
            lastLanes = parent.cycleLanes; lastPOI = parent.showPOI
            if parent.cycleLanes && style.source(withIdentifier: "stride-cycle") == nil {
                let tiles = MLNRasterTileSource(identifier: "stride-cycle",
                    tileURLTemplates: ["https://a.tile-cyclosm.openstreetmap.fr/cyclosm-lite/{z}/{x}/{y}.png"],
                    options: [.tileSize: 256, .attributionHTMLString: "© CyclOSM | OpenStreetMap contributors"])
                style.addSource(tiles)
                style.addLayer(MLNRasterStyleLayer(identifier: "stride-cycle", source: tiles))
            }
            if let layer = style.layer(withIdentifier: "stride-cycle") { layer.isVisible = parent.cycleLanes }
            for layer in style.layers where layer.identifier.lowercased().contains("poi") { layer.isVisible = parent.showPOI }
        }
    }
}

@MainActor @Observable
final class MapLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var focus: MapFocus?
    var message: String?
    private var requested = false
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyHundredMeters }

    func locate() {
        requested = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: requested = false; message = "Izinkan lokasi di Pengaturan untuk menggunakan posisi sekarang."
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if requested && manager.authorizationStatus != .notDetermined { locate() }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        requested = false
        if let coordinate = locations.last?.coordinate { focus = MapFocus(points: [coordinate]); message = nil }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        requested = false
        message = "Lokasi sekarang belum tersedia."
    }
}
