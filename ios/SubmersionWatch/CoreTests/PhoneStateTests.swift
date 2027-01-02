import XCTest

@testable import SubmersionWatchCore

final class PhoneStateTests: XCTestCase {
    /// As the phone's `WatchPhoneState.toJson` writes it.
    static let full = """
        {"v":1,"enabled":true,"diverName":"Alex","computedAt":1798000000,\
        "lastSurfacedAt":1797996400,"noFlyUntil":1798082800,"noFlyCategory":"deco",\
        "noFlyPreset":"strict","distanceUnit":"miles","timeFormat":"h12","sitesHash":"abc"}
        """

    func testDecodesEveryField() throws {
        let state = try XCTUnwrap(PhoneState.decode(Self.full))
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(state.diverName, "Alex")
        XCTAssertEqual(state.computedAt, Date(timeIntervalSince1970: 1_798_000_000))
        XCTAssertNil(state.inWaterSince)
        XCTAssertEqual(state.lastSurfacedAt, Date(timeIntervalSince1970: 1_797_996_400))
        XCTAssertEqual(state.noFlyUntil, Date(timeIntervalSince1970: 1_798_082_800))
        XCTAssertEqual(state.noFlyPreset, .strict)
        XCTAssertEqual(state.distanceUnit, .miles)
        XCTAssertEqual(state.timeFormat, .h12)
        XCTAssertEqual(state.sitesHash, "abc")
    }

    func testReadsTheDiverTheStateIsAbout() throws {
        let json = Self.full.replacingOccurrences(
            of: #""diverName":"Alex""#, with: #""diverName":"Alex","diverId":"a1""#)
        XCTAssertEqual(try XCTUnwrap(PhoneState.decode(json)).diverId, "a1")
        // A phone that does not send it yet.
        XCTAssertNil(try XCTUnwrap(PhoneState.decode(Self.full)).diverId)
    }

    func testAnotherDiversStateIsToldApart() throws {
        func state(_ id: String?, enabled: Bool = true) throws -> PhoneState {
            let diver = id.map { #","diverId":"\#($0)""# } ?? ""
            return try XCTUnwrap(
                PhoneState.decode(
                    """
                    {"v":1,"enabled":\(enabled),"diverName":"n"\(diver),"computedAt":1798000000,\
                    "noFlyPreset":"standard","distanceUnit":"kilometers","timeFormat":"h24",\
                    "sitesHash":""}
                    """))
        }
        XCTAssertTrue(try state("b").isForAnotherDiver(than: state("a")))
        XCTAssertFalse(try state("a").isForAnotherDiver(than: state("a")))
        // Nothing to compare: no state before, or one side names no diver.
        XCTAssertFalse(try state("a").isForAnotherDiver(than: nil))
        XCTAssertFalse(try state("a").isForAnotherDiver(than: state(nil)))
        XCTAssertFalse(try state(nil).isForAnotherDiver(than: state("a")))
    }

    func testOmittedInstantsAreNil() throws {
        let json = """
            {"v":1,"enabled":true,"diverName":"Alex","computedAt":1798000000,\
            "noFlyPreset":"standard","distanceUnit":"kilometers","timeFormat":"h24","sitesHash":""}
            """
        let state = try XCTUnwrap(PhoneState.decode(json))
        XCTAssertNil(state.inWaterSince)
        XCTAssertNil(state.lastSurfacedAt)
        XCTAssertNil(state.noFlyUntil)
        XCTAssertEqual(state.noFlyPreset, .standard)
    }

    func testANewerFormatIsNotGuessedAt() {
        XCTAssertNil(PhoneState.decode(Self.full.replacingOccurrences(of: "\"v\":1", with: "\"v\":2")))
    }

    func testMalformedTextIsNil() {
        XCTAssertNil(PhoneState.decode(""))
        XCTAssertNil(PhoneState.decode("not json"))
        XCTAssertNil(PhoneState.decode("[1,2]"))
        XCTAssertNil(PhoneState.decode("{\"v\":1}"))
    }

    func testUnknownKeysAndUnknownChoicesDoNotLoseTheState() throws {
        let json = """
            {"v":1,"enabled":true,"diverName":"Alex","computedAt":1798000000,\
            "noFlyPreset":"cautious","distanceUnit":"leagues","timeFormat":"sundial",\
            "sitesHash":"x","somethingNew":42}
            """
        let state = try XCTUnwrap(PhoneState.decode(json))
        XCTAssertEqual(state.noFlyPreset, .standard)
        XCTAssertEqual(state.distanceUnit, .kilometers)
        XCTAssertEqual(state.timeFormat, .h24)
    }

    func testTheDraftRuleIsADayOrTwo() {
        let surfaced = Date(timeIntervalSince1970: 1_798_000_000)
        XCTAssertEqual(
            NoFlyEstimate.draftDeadline(surfacedAt: surfaced, preset: .standard),
            surfaced.addingTimeInterval(24 * 3600))
        XCTAssertEqual(
            NoFlyEstimate.draftDeadline(surfacedAt: surfaced, preset: .strict),
            surfaced.addingTimeInterval(48 * 3600))
    }

    func testAStateNamesTheSiteListToHold() throws {
        let state = try XCTUnwrap(PhoneState.decode(Self.full))

        XCTAssertTrue(state.names(SiteCatalog(hash: "abc", sites: [])))
        // A list on its way from before, or another diver's.
        XCTAssertFalse(state.names(SiteCatalog(hash: "old", sites: [])))
        XCTAssertFalse(state.names(nil))
        // With the link off there is no list to hold.
        let off = try XCTUnwrap(
            PhoneState.decode(
                Self.full.replacingOccurrences(of: #""enabled":true"#, with: #""enabled":false"#)))
        XCTAssertFalse(off.names(SiteCatalog(hash: "abc", sites: [])))
    }
}
