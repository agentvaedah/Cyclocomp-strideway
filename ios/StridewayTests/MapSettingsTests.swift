import XCTest
import MapKit
@testable import Strideway

final class MapSettingsTests: XCTestCase {
    func testMapboxStylesUseAndroidRasterEndpointsAndAttribution() throws {
        let token = "pk.test-only.signature"
        for (base, id) in [(BaseMap.streets, "streets-v12"), (.outdoors, "outdoors-v12"), (.mapboxSatellite, "satellite-streets-v12")] {
            guard case .json(let json) = base.style(token: token) else { return XCTFail("Missing style") }
            let decoded = try JSONDecoder().decode(StyleDocument.self, from: Data(json.utf8))
            let source = try XCTUnwrap(decoded.sources["stride-mapbox"])
            XCTAssertEqual(source.tiles, ["https://api.mapbox.com/styles/v1/mapbox/\(id)/tiles/512/{z}/{x}/{y}@2x?access_token=\(token)"])
            XCTAssertEqual(source.tileSize, 512)
            XCTAssertTrue(source.attribution.contains("OpenStreetMap"))
            XCTAssertTrue(source.attribution.contains("Mapbox"))
            XCTAssertEqual(decoded.layers.first?.source, "stride-mapbox")
        }
    }

    func testMissingAndNonPublicTokensFallBackAndOtherMapsIgnoreToken() {
        let fallback = BaseMap.standard.style(token: nil)
        for invalid in [nil, "", "pk.", "sk.test", "pk.test&other=1", "pk.test/fragment"] as [String?] {
            XCTAssertEqual(BaseMap.outdoors.style(token: invalid), fallback)
        }
        for base in BaseMap.allCases where base.mapboxStyle == nil {
            XCTAssertEqual(base.style(token: "pk.test-only"), base.style(token: nil))
        }
    }

    func testKeychainReplacementAndRemovalAreIsolatedByAccount() throws {
        let service = "strideway.tests." + UUID().uuidString
        let token = KeychainCredential(service: service, account: "mapbox")
        let coach = KeychainCredential(service: service, account: "openrouter")
        defer { try? token.set(nil); try? coach.set(nil) }
        try coach.set("local-coach-fixture")
        try token.set("pk.first")
        try token.set("pk.second")
        XCTAssertEqual(try token.read(), "pk.second")
        try token.set(nil)
        XCTAssertNil(try token.read())
        XCTAssertEqual(try coach.read(), "local-coach-fixture")
    }

    func testPlannerSearchRejectsDistantResultsAndHandlesAntimeridian() {
        let jakarta = MKCoordinateRegion(center: .init(latitude: -6.175, longitude: 106.825),
                                         span: .init(latitudeDelta: 0.2, longitudeDelta: 0.2))
        XCTAssertTrue(jakarta.containsPlace(.init(latitude: -6.18, longitude: 106.82)))
        XCTAssertFalse(jakarta.containsPlace(.init(latitude: 47.61, longitude: -122.33)))
        let crossing = MKCoordinateRegion(southwest: .init(latitude: -1, longitude: 179.5),
                                          northeast: .init(latitude: 3, longitude: -179.5))
        XCTAssertEqual(crossing.center.latitude, 1)
        XCTAssertEqual(abs(crossing.center.longitude), 180)
        XCTAssertTrue(crossing.containsPlace(.init(latitude: 2.99, longitude: -179.51)))
        XCTAssertTrue(crossing.containsPlace(.init(latitude: 0, longitude: -179.99)))
        XCTAssertFalse(crossing.containsPlace(.init(latitude: 0, longitude: -170)))
    }

    private struct StyleDocument: Decodable {
        struct Source: Decodable { let tiles: [String]; let tileSize: Int; let attribution: String }
        struct Layer: Decodable { let source: String }
        let sources: [String: Source]
        let layers: [Layer]
    }
}
