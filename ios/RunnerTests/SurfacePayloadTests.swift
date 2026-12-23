@testable import Runner
import XCTest

/// The Swift end of `surface_status_payload.dart` (issue #5255).
class SurfacePayloadTests: XCTestCase {
  private let hour: TimeInterval = 3600
  private let end = Date(timeIntervalSince1970: 1_798_053_600)
  private var deadline: Date { end + 24 * hour }

  /// The document `surface_status_payload_test.dart` expects Dart to write.
  private func json(
    lastDiveEnd: String = "1798053600000", noFlyUntil: String = "1798140000000",
    inWaterSince: String = "null", extra: String = ""
  ) -> String {
    """
    {"version": 1, "lastDiveEnd": \(lastDiveEnd), "noFlyUntil": \(noFlyUntil),
     "inWaterSince": \(inWaterSince), "use24Hour": true, "language": "en",
     "rightToLeft": false, \(extra)
     "labels": {"surfaceInterval": "Surface interval", "surfaceIntervalShort": "SI",
      "noFly": "No-fly", "since": "Since {time}", "until": "Until {time}",
      "guideline": "24 h guideline, decompression dive", "clear": "No flying restriction",
      "noRecentDives": "No recent dives", "inWater": "Dive in progress",
      "didYouSurface": "Did you surface? Open Submersion"}}
    """
  }

  func testReadsTheDocumentDartWrites() throws {
    let payload = try SurfacePayload(json: json())

    XCTAssertEqual(payload.lastDiveEnd, end)
    XCTAssertEqual(payload.noFlyUntil, deadline)
    XCTAssertNil(payload.inWaterSince)
    XCTAssertTrue(payload.use24Hour)
    XCTAssertEqual(payload.labels.surfaceIntervalShort, "SI")
    XCTAssertEqual(payload.labels.guideline, "24 h guideline, decompression dive")
  }

  func testIgnoresAKeyItDoesNotKnow() throws {
    XCTAssertEqual(
      try SurfacePayload(json: json(extra: "\"later\": 1,")), try SurfacePayload(json: json()))
  }

  func testRefusesWhatIsNotTheDocument() {
    XCTAssertThrowsError(try SurfacePayload(json: "{}"))
  }

  func testPhasesFollowTheDeadlineAnd48Hours() throws {
    let payload = try SurfacePayload(json: json())

    XCTAssertEqual(payload.phase(at: deadline - 1), .noFly)
    XCTAssertEqual(payload.phase(at: deadline), .clear)
    XCTAssertEqual(payload.phase(at: end + 48 * hour - 1), .clear)
    XCTAssertEqual(payload.phase(at: end + 48 * hour), .none)
  }

  func testAnOpenDraftIsAskedAboutAfterSixHours() throws {
    let payload = try SurfacePayload(json: json(noFlyUntil: "null", inWaterSince: "1798053600000"))

    XCTAssertEqual(payload.phase(at: end + 6 * hour - 1), .inWater)
    XCTAssertEqual(payload.phase(at: end + 6 * hour), .didYouSurface)
    XCTAssertEqual(payload.timelineDates(from: end + hour), [end + hour, end + 6 * hour])
  }

  func testTheTimelineChangesWhenThePhaseDoes() throws {
    let payload = try SurfacePayload(json: json())

    XCTAssertEqual(
      payload.timelineDates(from: end + hour), [end + hour, deadline, end + 48 * hour])
    XCTAssertEqual(
      payload.timelineDates(from: deadline + hour), [deadline + hour, end + 48 * hour])
    XCTAssertEqual(payload.timelineDates(from: end + 60 * hour), [end + 60 * hour])
  }

  func testAStrictDecoDeadlineAt48HoursIsOneEntry() throws {
    let payload = try SurfacePayload(json: json(noFlyUntil: "1798226400000"))

    XCTAssertEqual(payload.timelineDates(from: end + hour), [end + hour, end + 48 * hour])
  }

  func testTheCountdownStopsAtTheDeadline() throws {
    let payload = try SurfacePayload(json: json())

    XCTAssertEqual(payload.countdownRange(at: end + hour), (end + hour)...deadline)
    XCTAssertNil(payload.countdownRange(at: deadline))
    XCTAssertNil(payload.countdownRange(at: deadline + hour))
  }

  func testClockTimesFollowTheDiversSettingAndThePhonesZone() throws {
    let zone = try XCTUnwrap(TimeZone(identifier: "America/Cancun"))
    let payload = try SurfacePayload(json: json())
    XCTAssertEqual(payload.since(in: zone), "Since \(payload.clock(end, in: zone))")
    XCTAssertTrue(payload.clock(end, in: zone).contains("14:20"), payload.clock(end, in: zone))

    let twelveHour = try SurfacePayload(
      json: json().replacingOccurrences(of: "\"use24Hour\": true", with: "\"use24Hour\": false"))
    XCTAssertTrue(twelveHour.clock(end, in: zone).contains("2:20"), twelveHour.clock(end, in: zone))
  }

  func testSurvivesTheTripThroughTheSharedFile() throws {
    let payload = try SurfacePayload(json: json())
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: url) }

    try payload.save(to: url)
    XCTAssertEqual(SurfacePayload.load(from: url), payload)
    XCTAssertNil(SurfacePayload.load(from: url.appendingPathExtension("missing")))
  }

  func testAFileItCannotReadIsNotAMissingOne() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString + ".json")
    XCTAssertFalse(SurfacePayload.isUnreadable(at: url))

    try Data("{".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    XCTAssertTrue(SurfacePayload.isUnreadable(at: url))

    try SurfacePayload(json: json()).save(to: url)
    XCTAssertFalse(SurfacePayload.isUnreadable(at: url))
  }
}
