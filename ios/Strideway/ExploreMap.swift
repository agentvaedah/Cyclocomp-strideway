import MapLibre
import MapKit
import SwiftUI

struct MapFocus {
    let id = UUID()
    let points: [CLLocationCoordinate2D]
    /// Follow mode recentres without undoing the rider's zoom.
    var keepZoom = false
}

/// The Android base styles, attribution and third-party map layers use the same MapLibre renderer.
struct ExploreMap: UIViewRepresentable {
    @Environment(MapboxAccess.self) private var access
    let base: BaseMap
    let pitched: Bool
    let cycleLanes: Bool
    let showPOI: Bool
    let geometry: [TrackSegment]
    var planned: [TrackSegment] = []
    var markers: [CLLocationCoordinate2D] = []
    var compact = false
    var rider: CLLocationCoordinate2D?
    var onGesture: (() -> Void)?
    let revision: UUID
    let focus: MapFocus?
    let onTap: (CLLocationCoordinate2D) -> Void
    let onMove: (CLLocationCoordinate2D) -> Void
    let onError: (String) -> Void
    var onViewportChange: ((MKCoordinateRegion) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> MLNMapView {
        let style = base.style(token: access.token)
        let map: MLNMapView
        switch style {
        case .url(let url): map = MLNMapView(frame: .zero, styleURL: url)
        case .json(let json): map = MLNMapView(frame: .zero, styleJSON: json)
        }
        let c = context.coordinator
        c.style = style
        let logo = UIButton(type: .custom)
        logo.setImage(UIImage(named: "MapboxWordmark")?.withRenderingMode(.alwaysOriginal), for: .normal)
        logo.accessibilityLabel = "Mapbox"
        logo.addAction(UIAction { _ in UIApplication.shared.open(URL(string: "https://www.mapbox.com/about/maps/")!) }, for: .touchUpInside)
        logo.translatesAutoresizingMaskIntoConstraints = false
        map.addSubview(logo)
        NSLayoutConstraint.activate([
            logo.leadingAnchor.constraint(equalTo: map.leadingAnchor, constant: 8),
            logo.bottomAnchor.constraint(equalTo: map.bottomAnchor, constant: -4),
            logo.widthAnchor.constraint(equalToConstant: 88), logo.heightAnchor.constraint(equalToConstant: 23)
        ])
        c.wordmark = logo
        map.delegate = context.coordinator
        map.setCenter(.init(latitude: -6.2, longitude: 106.8456), zoomLevel: 12, animated: false)
        map.compassViewPosition = .topRight
        map.compassViewMargins = CGPoint(x: 12, y: compact ? 8 : 105)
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
        let requested = base.style(token: access.token)
        if requested != c.style {
            c.style = requested
            c.reportedTileError = false
            switch requested {
            case .url(let url): map.styleURL = url
            case .json(let json): map.styleJSON = json
            }
        }
        if case .json = requested {
            c.wordmark?.isHidden = false
            map.logoView.isHidden = true
        } else {
            c.wordmark?.isHidden = true
            map.logoView.isHidden = false
        }
        if c.pitch != pitched {
            c.pitch = pitched
            let camera = map.camera
            camera.pitch = pitched ? 60 : 0
            map.setCamera(camera, animated: true)
        }
        if c.revision != revision {
            c.revision = revision
            if let annotations = map.annotations { map.removeAnnotations(annotations) }
            for segment in planned where segment.coordinates.count > 1 {
                let line = MLNPolyline(coordinates: segment.coordinates, count: UInt(segment.coordinates.count))
                line.title = "Rute terpasang"
                map.addAnnotation(line)
            }
            for (index, coordinate) in markers.enumerated() {
                let pin = MLNPointAnnotation()
                pin.coordinate = coordinate
                pin.title = String(index + 1)
                map.addAnnotation(pin)
            }
            for segment in geometry where segment.coordinates.count > 1 {
                let line = MLNPolyline(coordinates: segment.coordinates, count: UInt(segment.coordinates.count))
                map.addAnnotation(line)
            }
            c.dot = nil
        }
        if let rider {
            if let dot = c.dot { dot.coordinate = rider } else {
                let dot = MLNPointAnnotation()
                dot.coordinate = rider
                dot.title = Coordinator.riderTitle
                map.addAnnotation(dot)
                c.dot = dot
            }
        } else if let dot = c.dot { map.removeAnnotation(dot); c.dot = nil }
        if let focus, c.focus != focus.id, let first = focus.points.first {
            c.focus = focus.id
            if focus.points.count == 1 {
                if focus.keepZoom && map.zoomLevel >= 13 { map.setCenter(first, animated: true) }
                else { map.setCenter(first, zoomLevel: focus.keepZoom ? 16 : 15, animated: true) }
            } else {
                map.setVisibleCoordinates(focus.points, count: UInt(focus.points.count),
                                          edgePadding: compact ? .init(top: 24, left: 20, bottom: 30, right: 20)
                                            : .init(top: 135, left: 44, bottom: 130, right: 55), animated: true)
            }
        }
        if let style = map.style, c.lastLanes != cycleLanes || c.lastPOI != showPOI { c.layers(style) }
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var style: BaseMap.Style?
        weak var wordmark: UIButton?
        var reportedTileError = false
        var parent: ExploreMap
        var focus, revision: UUID?
        var pitch: Bool?
        static let riderTitle = "Posisi sekarang"
        var dot: MLNPointAnnotation?
        func mapView(_ map: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard (annotation.title ?? nil) == Self.riderTitle else { return nil }
            if let view = map.dequeueReusableAnnotationView(withIdentifier: "rider") { return view }
            let view = MLNAnnotationView(reuseIdentifier: "rider")
            view.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
            view.backgroundColor = UIColor(Color.signal)
            view.layer.cornerRadius = 13
            view.layer.borderColor = UIColor.white.cgColor
            view.layer.borderWidth = 4
            view.layer.shadowOpacity = 0.35
            view.layer.shadowRadius = 4
            view.layer.shadowOffset = .zero
            view.isAccessibilityElement = true
            view.accessibilityLabel = Self.riderTitle
            return view
        }
        func mapView(_ map: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let gestures: MLNCameraChangeReason = [.gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut,
                                                   .gestureOneFingerZoom, .gestureTilt]
            if !reason.intersection(gestures).isEmpty { DispatchQueue.main.async { [weak self] in self?.parent.onGesture?() } }
        }
        var lastLanes, lastPOI: Bool?
        init(parent: ExploreMap) { self.parent = parent }

        @objc func tap(_ sender: UITapGestureRecognizer) {
            guard let map = sender.view as? MLNMapView else { return }
            parent.onTap(map.convert(sender.location(in: map), toCoordinateFrom: map))
        }
        func mapView(_ map: MLNMapView, regionDidChangeAnimated animated: Bool) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let center = map.centerCoordinate
                self.parent.onMove(center)
                if let changed = self.parent.onViewportChange {
                    let bounds = map.visibleCoordinateBounds
                    changed(MKCoordinateRegion(southwest: bounds.sw, northeast: bounds.ne))
                }
            }
        }
        func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) { layers(style) }
        func mapViewDidFailLoadingMap(_ map: MLNMapView, withError error: Error) {
            DispatchQueue.main.async { [weak self] in self?.parent.onError("Peta dasar tidak dapat dimuat. Periksa koneksi atau ganti lapisan.") }
        }
        func mapView(_ map: MLNMapView, tileDidTriggerAction operation: MLNTileOperation, x: Int, y: Int, z: Int,
                     wrap: Int, overscaledZ: Int, sourceID: String) {
            guard operation == .error, sourceID == "stride-mapbox" else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, case .json = self.style, !self.reportedTileError else { return }
                self.reportedTileError = true
                self.parent.onError("Ubin Mapbox gagal dimuat. Periksa koneksi, token publik dan kuota, atau pilih peta Standar.")
            }
        }
        func mapView(_ map: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            annotation.title == "Rute terpasang" ? .systemCyan : UIColor(Color.signal)
        }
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

// Preserve track segments, route overlays and camera follow on maps using a token-backed style.
struct RouteTileMap: View {
    let base: BaseMap
    let segments: [TrackSegment]
    var planned: [TrackSegment] = []
    var stops: [GeoSample] = []
    var follow = false
    var showLatest = false
    var onTap: (CLLocationCoordinate2D) -> Void = { _ in }
    var onViewportChange: ((MKCoordinateRegion) -> Void)?
    @State private var revision = UUID()
    @State private var focus: MapFocus?
    @State private var error: String?

    var body: some View {
        ExploreMap(base: base, pitched: false, cycleLanes: false, showPOI: false,
                   geometry: segments, planned: planned, markers: pins, compact: true,
                   revision: revision, focus: focus, onTap: onTap, onMove: { _ in }, onError: { error = $0 },
                   onViewportChange: onViewportChange)
            .accessibilityLabel("Peta lintasan")
            .onAppear { refresh() }
            .onChange(of: segments) { refresh() }
            .onChange(of: planned) { refresh() }
            .onChange(of: stops) { refresh() }
            .onChange(of: base) { error = nil }
            .overlay(alignment: .topLeading) {
                if let error {
                    Button { self.error = nil } label: { Label(error, systemImage: "xmark.circle") }
                        .font(.caption).padding(6).background(.regularMaterial)
                }
            }
    }

    private var pins: [CLLocationCoordinate2D] {
        if showLatest, let latest = segments.last?.coordinates.last { return [latest] }
        return stops.map(\.coordinate)
    }

    private func refresh() {
        revision = UUID()
        if follow, let latest = segments.last?.coordinates.last { focus = MapFocus(points: [latest]); return }
        let points = segments.flatMap(\.coordinates) + planned.flatMap(\.coordinates) + pins
        focus = points.isEmpty ? nil : MapFocus(points: points)
    }
}
