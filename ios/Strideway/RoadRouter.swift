import CoreLocation

/// BRouter accepts the user's ordered stops in lon,lat order. A failed request has no geometry.
struct RoadRouter {
    let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    func calculate(stops: [GeoSample], sport: Sport, alternative: Int) async throws -> RouteShape {
        guard (2...16).contains(stops.count) else { throw StrideError("Pilih 2 sampai 16 titik singgah.") }
        var url = URLComponents(string: "https://brouter.de/brouter")!
        url.queryItems = [
            URLQueryItem(name: "lonlats", value: stops.map { "\($0.longitude),\($0.latitude)" }.joined(separator: "|")),
            URLQueryItem(name: "profile", value: sport == .ride ? "trekking" : "hiking-beta"),
            URLQueryItem(name: "alternativeidx", value: String(alternative)),
            URLQueryItem(name: "format", value: "geojson"),
            URLQueryItem(name: "turnInstructionMode", value: "2")
        ]
        let request = URLRequest(url: url.url!, timeoutInterval: 35)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count <= TrackDocuments.maxBytes else {
            throw StrideError("BRouter tidak dapat menemukan jalan melalui semua titik.")
        }
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Geometry: Decodable { let type: String; let coordinates: [[Double]] }
                struct Properties: Decodable { let voicehints: [[Double]]? }
                let properties: Properties?
                let geometry: Geometry
            }
            let features: [Feature]
        }
        guard let feature = try? JSONDecoder().decode(Collection.self, from: data).features.first else { throw StrideError("Balasan BRouter tidak valid.") }
        let line = feature.geometry
        guard
              line.type == "LineString", (2...TrackDocuments.maxPoints).contains(line.coordinates.count) else {
            throw StrideError("BRouter tidak mengembalikan lintasan jalan yang valid.")
        }
        let points = try line.coordinates.map { values -> GeoSample in
            guard values.count >= 2, CLLocationCoordinate2DIsValid(.init(latitude: values[1], longitude: values[0])) else {
                throw StrideError("Koordinat rute tidak valid.")
            }
            let h = values.count >= 3 && values[2] > -1000 && values[2] < 10000 ? values[2] : nil
            return GeoSample(latitude: values[1], longitude: values[0], altitude: h)
        }
        let turns = feature.properties?.voicehints?.compactMap { row -> RouteTurn? in
            guard row.count >= 2, row.prefix(3).allSatisfy({ abs($0) <= 1_000_000 }) else { return nil }
            return RouteTurn(hint: row.prefix(3).map(Int.init), count: points.count)
        }
        return RouteShape(name: "Rute \(sport.title.lowercased())", sport: sport, samples: points, stops: stops, source: "BRouter", turns: turns)
    }
}
