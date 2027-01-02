import XCTest

@testable import SubmersionWatchCore

final class TargetsTests: XCTestCase {
    private let here = GeoPoint(lat: 0, lon: 0)

    /// A point [km] east of the origin along the equator.
    private func east(_ km: Double) -> GeoPoint { GeoPoint(lat: 0, lon: km / 111.195) }

    private func site(
        _ id: String, _ km: Double, shore: Double? = nil, features: [SiteFeature] = []
    ) -> Site {
        Site(id: id, name: "Site \(id)", point: east(km), shoreBearingDeg: shore, features: features)
    }

    func testSitesComeNearestFirst() {
        let catalog = SiteCatalog(hash: "h", sites: [site("far", 50), site("near", 1), site("mid", 5)])
        let targets = Targets.nearest(catalog: catalog, entryPoint: nil, from: here, limit: 30)
        XCTAssertEqual(targets.map(\.id), ["site:near", "site:mid", "site:far"])
        XCTAssertEqual(targets.map(\.kind), [.site, .site, .site])
    }

    func testTheEntryPointLeads() {
        let catalog = SiteCatalog(hash: "h", sites: [site("near", 1)])
        let targets = Targets.nearest(catalog: catalog, entryPoint: east(9), from: here, limit: 30)
        XCTAssertEqual(targets.map(\.id), ["entry", "site:near"])
        XCTAssertEqual(targets.first?.kind, .entryPoint)
        XCTAssertEqual(targets.first?.point, east(9))
    }

    func testASitesShoreBearingAndFeaturesFollowIt() {
        let mooring = SiteFeature(id: "f1", name: "North mooring", type: "mooring", point: east(1.1))
        let wreck = SiteFeature(id: "f2", name: "", type: "wreck", point: east(1.2))
        let catalog = SiteCatalog(
            hash: "h", sites: [site("far", 5), site("near", 1, shore: 275, features: [mooring, wreck])])
        let targets = Targets.nearest(catalog: catalog, entryPoint: nil, from: here, limit: 30)

        XCTAssertEqual(
            targets.map(\.id), ["site:near", "shore:near", "feature:f1", "feature:f2", "site:far"])
        let shore = targets[1]
        XCTAssertEqual(shore.kind, .shoreBearing)
        XCTAssertNil(shore.point)
        XCTAssertEqual(shore.magneticBearing, 275)
        XCTAssertEqual(shore.name, "Site near")
        XCTAssertEqual(targets[2].name, "North mooring")
        XCTAssertEqual(targets[2].featureType, "mooring")
        // An unnamed feature keeps an empty name; the app shows its type.
        XCTAssertEqual(targets[3].name, "")
        XCTAssertEqual(targets[3].featureType, "wreck")
    }

    func testTheListIsCutAtTheLimit() {
        let sites = (0..<3000).map { site("\($0)", Double($0) * 0.5 + 0.1) }
        let targets = Targets.nearest(
            catalog: SiteCatalog(hash: "h", sites: sites), entryPoint: here, from: here, limit: 30)
        XCTAssertEqual(targets.count, 30)
        XCTAssertEqual(targets.first?.id, "entry")
        XCTAssertEqual(targets[1].id, "site:0")
    }

    func testNoCatalogAndNoEntryPointIsEmpty() {
        XCTAssertTrue(Targets.nearest(catalog: nil, entryPoint: nil, from: here, limit: 30).isEmpty)
    }

    func testAnEmptyCatalogStillOffersTheEntryPoint() {
        let targets = Targets.nearest(
            catalog: SiteCatalog(hash: "", sites: []), entryPoint: east(2), from: here, limit: 30)
        XCTAssertEqual(targets.map(\.id), ["entry"])
    }

    func testDecodesWhatThePhoneSends() throws {
        // As the phone's `WatchSiteCatalog.toJsonString` writes it.
        let json = """
            {"v":1,"hash":"abc","sites":[\
            {"id":"s1","name":"\u{0627}\u{0644}\u{062B}\u{0642}\u{0628} \u{0627}\u{0644}\u{0623}\u{0632}\u{0631}\u{0642}",\
            "lat":28.57,"lon":34.54,"shoreBearingDeg":275,\
            "features":[{"id":"f1","name":"Arch \u{1F419}","type":"swimThrough","lat":28.571,"lon":34.541}]},\
            {"id":"s2","name":"Reef","lat":1,"lon":2,"features":[]}]}
            """
        let catalog = try XCTUnwrap(SiteCatalog.decode(Data(json.utf8)))

        XCTAssertEqual(catalog.hash, "abc")
        XCTAssertEqual(catalog.sites.count, 2)
        XCTAssertEqual(
            catalog.sites[0].name,
            "\u{0627}\u{0644}\u{062B}\u{0642}\u{0628} \u{0627}\u{0644}\u{0623}\u{0632}\u{0631}\u{0642}")
        XCTAssertEqual(catalog.sites[0].shoreBearingDeg, 275)
        XCTAssertEqual(catalog.sites[0].features.first?.name, "Arch \u{1F419}")
        XCTAssertEqual(catalog.sites[0].features.first?.type, "swimThrough")
        XCTAssertNil(catalog.sites[1].shoreBearingDeg)
        XCTAssertTrue(catalog.sites[1].features.isEmpty)
    }

    func testOneBadSiteDoesNotLoseTheRest() throws {
        let json = """
            {"v":1,"hash":"abc","sites":[{"id":"bad","name":"No position"},\
            {"id":"s2","name":"Reef","lat":1,"lon":2,"features":[{"id":"f","name":"x"}]}]}
            """
        let catalog = try XCTUnwrap(SiteCatalog.decode(Data(json.utf8)))
        XCTAssertEqual(catalog.sites.map(\.id), ["s2"])
        XCTAssertTrue(catalog.sites[0].features.isEmpty)
    }

    func testAPositionOfWholeDegreesIsStillANumber() throws {
        // 0 and 1 must not be mistaken for false and true.
        let json = "{\"v\":1,\"hash\":\"\",\"sites\":[{\"id\":\"s\",\"name\":\"Null Island\",\"lat\":0,\"lon\":1}]}"
        let catalog = try XCTUnwrap(SiteCatalog.decode(Data(json.utf8)))
        XCTAssertEqual(catalog.sites.first?.point, GeoPoint(lat: 0, lon: 1))
    }

    func testATrueOrFalsePositionIsNotANumber() throws {
        let json = "{\"v\":1,\"hash\":\"\",\"sites\":[{\"id\":\"s\",\"name\":\"x\",\"lat\":true,\"lon\":false}]}"
        let catalog = try XCTUnwrap(SiteCatalog.decode(Data(json.utf8)))
        XCTAssertTrue(catalog.sites.isEmpty)
    }

    func testANewerFormatOrRubbishIsNil() {
        XCTAssertNil(SiteCatalog.decode(Data("{\"v\":2,\"hash\":\"\",\"sites\":[]}".utf8)))
        XCTAssertNil(SiteCatalog.decode(Data("nope".utf8)))
        XCTAssertNil(SiteCatalog.decode(Data()))
    }

    func testABearingToAPlaceNeedsTheDeclination() {
        // Due east along the equator is 090 true.
        let place = Target(id: "site:a", name: "A", kind: .site, point: east(5))
        XCTAssertEqual(
            Targets.magneticBearing(to: place, from: here, declination: 15) ?? -1, 75,
            accuracy: 0.001)
        XCTAssertEqual(
            Targets.magneticBearing(to: place, from: here, declination: -10) ?? -1, 100,
            accuracy: 0.001)
        // Unknown declination: a true bearing is not offered as a magnetic one.
        XCTAssertNil(Targets.magneticBearing(to: place, from: here, declination: nil))
    }

    func testABearingToShoreIsItsOwnWhateverTheDeclination() {
        let shore = Target(
            id: "shore:a", name: "A", kind: .shoreBearing, point: nil, magneticBearing: 275)
        XCTAssertEqual(Targets.magneticBearing(to: shore, from: here, declination: nil), 275)
        XCTAssertEqual(Targets.magneticBearing(to: shore, from: here, declination: 15), 275)
    }

    func testTheArrowTurnsOnlyFromAHeadingThatCanBeTrusted() {
        func heading(_ degrees: Double, accuracy: Double = 8) -> HeadingReading {
            HeadingReading(magnetic: degrees, accuracyDegrees: accuracy, fieldMicrotesla: 48)
        }
        XCTAssertEqual(Targets.arrowTurn(toward: 90, heading: heading(30)), 60)
        // Across north, the short way round.
        XCTAssertEqual(Targets.arrowTurn(toward: 10, heading: heading(350)), 20)
        XCTAssertEqual(Targets.arrowTurn(toward: 350, heading: heading(10)), -20)
        // No heading, or one the compass does not trust: no arrow, since
        // one drawn anyway would point somewhere with nothing behind it.
        XCTAssertNil(Targets.arrowTurn(toward: 90, heading: nil))
        XCTAssertNil(Targets.arrowTurn(toward: 90, heading: heading(30, accuracy: 60)))
    }
}
