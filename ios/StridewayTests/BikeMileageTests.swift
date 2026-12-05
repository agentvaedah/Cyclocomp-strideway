import XCTest
@testable import Strideway

final class BikeMileageTests: XCTestCase {
    let install = Date(timeIntervalSince1970: 1_000)
    func testOnlyRidesSinceInstallCountAndUsedKmDoNotShortenServiceInterval() {
        let rides = [BikeMileage(start: install.addingTimeInterval(-1), meters: 10_000),
                     BikeMileage(start: install, meters: 8_600)]
        let wear = BikeWear(installed: install, initialKm: 50, intervalKm: 10, lastReplacement: nil,
                            lastService: nil, rides: rides)
        XCTAssertEqual(wear.lifetimeKm, 58.6, accuracy: 1e-6)
        XCTAssertEqual(wear.remainingKm, 1.4, accuracy: 1e-6)
        XCTAssertEqual(wear.status, "Segera servis")
    }

    func testReplacementResetsLifetimeAndServiceResetsOnlyMaintenance() {
        let replaced = install.addingTimeInterval(100), serviced = install.addingTimeInterval(200)
        let rides = [BikeMileage(start: install, meters: 500_000), BikeMileage(start: replaced, meters: 20_000),
                     BikeMileage(start: serviced, meters: 11_000)]
        let wear = BikeWear(installed: install, initialKm: 50, intervalKm: 10, lastReplacement: replaced,
                            lastService: serviced, rides: rides)
        XCTAssertEqual(wear.lifetimeKm, 31)
        XCTAssertEqual(wear.sinceServiceKm, 11)
        XCTAssertEqual(wear.status, "Waktunya servis")
    }
}
