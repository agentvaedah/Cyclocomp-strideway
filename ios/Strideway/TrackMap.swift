import MapKit
import SwiftUI

struct TrackMap: View {
    let segments: [TrackSegment]
    let follow: Bool
    let emptyMessage: String
    var planned: [TrackSegment] = []
    @Environment(MapboxAccess.self) private var access
    @AppStorage("map.base") private var base = BaseMap.standard
    @State private var position = MapCameraPosition.automatic
    private var latest: CLLocationCoordinate2D? { segments.last?.coordinates.last }

    var body: some View {
        Group {
            if latest != nil || !planned.isEmpty {
                if base.mapboxStyle != nil, access.token != nil {
                    RouteTileMap(base: base, segments: segments, planned: planned, follow: follow, showLatest: true)
                } else {
                    appleMap
                }
            } else {
                empty
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var appleMap: some View {
        Map(position: $position, interactionModes: follow && latest != nil ? [] : .all) {
            ForEach(planned) { segment in
                if segment.coordinates.count > 1 {
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(Color.cyan, style: StrokeStyle(lineWidth: 4, dash: [7, 5]))
                }
            }
            ForEach(segments) { segment in
                if segment.coordinates.count > 1 {
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(Color.signal, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
            }
            if let latest { Annotation("Titik terakhir", coordinate: latest) {
                Circle().fill(Color.signal).strokeBorder(.white, lineWidth: 2)
                    .frame(width: 14, height: 14)
            }
            .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onChange(of: segments.last?.coordinates.count, initial: true) { _, _ in center() }
        .onChange(of: segments.count) { _, _ in center() }
        .accessibilityLabel("Peta lintasan")
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "location.viewfinder").font(.largeTitle).foregroundStyle(Color.signal)
            Text(emptyMessage).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.panel)
    }

    private func center() {
        if follow, let latest {
            position = .region(MKCoordinateRegion(center: latest, latitudinalMeters: 600, longitudinalMeters: 600))
        } else if latest == nil {
            position = .automatic
        }
    }
}
