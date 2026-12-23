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
}
