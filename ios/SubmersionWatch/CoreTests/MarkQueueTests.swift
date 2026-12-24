import XCTest

@testable import SubmersionWatchCore

private final class MemoryStorage: MarkStorage {
    var data: Data?
    var saves = 0
    func load() -> Data? { data }
    func save(_ data: Data) {
        self.data = data
        saves += 1
    }
}

final class MarkQueueTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let fix = Fix(
        point: GeoPoint(lat: 47.6, lon: -122.3), accuracyMeters: 8,
        at: Date(timeIntervalSince1970: 1_797_999_990))

    func testEnterThenSurfaceMakesAPairInOrder() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: fix)
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(2400), fix: nil))

        XCTAssertEqual(queue.unsent.map(\.id), [entered.id, surfaced.id])
        XCTAssertEqual(entered.action, .entered)
        XCTAssertNil(entered.enteredId)
        XCTAssertEqual(surfaced.action, .surfaced)
        XCTAssertEqual(surfaced.enteredId, entered.id)
        XCTAssertNotEqual(entered.id, surfaced.id)
        XCTAssertNil(queue.openEntered)
        XCTAssertEqual(queue.lastSurfaced?.id, surfaced.id)
    }

    func testSurfaceWithNoDiveOpenDoesNothing() {
        let queue = MarkQueue(storage: MemoryStorage())
        XCTAssertNil(queue.surface(at: t0, fix: nil))
        XCTAssertTrue(queue.unsent.isEmpty)
    }

    func testASecondEnterWhileOpenKeepsTheOpenDive() {
        let queue = MarkQueue(storage: MemoryStorage())
        let first = queue.enter(at: t0, fix: nil)
        let second = queue.enter(at: t0.addingTimeInterval(30), fix: fix)

        XCTAssertEqual(second, first)
        XCTAssertEqual(queue.unsent.count, 1)
    }

    func testAnOpenDiveSurvivesARelaunch() {
        let storage = MemoryStorage()
        let entered = MarkQueue(storage: storage).enter(at: t0, fix: fix)

        let relaunched = MarkQueue(storage: storage)
        XCTAssertEqual(relaunched.openEntered, entered)
        XCTAssertEqual(relaunched.unsent, [entered])
        XCTAssertEqual(relaunched.surface(at: t0.addingTimeInterval(60), fix: nil)?.enteredId, entered.id)
    }

    func testConfirmingRemovesFromUnsentAndKeepsTheHistory() throws {
        let storage = MemoryStorage()
        let queue = MarkQueue(storage: storage)
        let entered = queue.enter(at: t0, fix: nil)
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(60), fix: nil))

        queue.confirmSent(id: entered.id)
        XCTAssertEqual(queue.unsent, [surfaced])
        queue.confirmSent(id: surfaced.id)
        XCTAssertTrue(queue.unsent.isEmpty)

        let relaunched = MarkQueue(storage: storage)
        XCTAssertTrue(relaunched.unsent.isEmpty)
        XCTAssertEqual(relaunched.lastSurfaced, surfaced)
        XCTAssertEqual(relaunched.lastEntered, entered)
        XCTAssertNil(relaunched.openEntered)
    }

    func testConfirmingAnUnknownIdIsHarmless() {
        let queue = MarkQueue(storage: MemoryStorage())
        _ = queue.enter(at: t0, fix: nil)
        queue.confirmSent(id: "nope")
        XCTAssertEqual(queue.unsent.count, 1)
    }

    func testCorruptStorageLoadsAsEmptyAndWorks() {
        let storage = MemoryStorage()
        storage.data = Data("not json".utf8)
        let queue = MarkQueue(storage: storage)

        XCTAssertTrue(queue.unsent.isEmpty)
        XCTAssertNil(queue.openEntered)
        XCTAssertEqual(queue.enter(at: t0, fix: nil).action, .entered)
        XCTAssertEqual(MarkQueue(storage: storage).unsent.count, 1)
    }

    func testOnlyTheNewestSentMarksAreKept() {
        let storage = MemoryStorage()
        let queue = MarkQueue(storage: storage)
        for dive in 0..<30 {
            let start = t0.addingTimeInterval(Double(dive) * 7200)
            let entered = queue.enter(at: start, fix: nil)
            let surfaced = queue.surface(at: start.addingTimeInterval(2400), fix: nil)!
            queue.confirmSent(id: entered.id)
            queue.confirmSent(id: surfaced.id)
        }
        XCTAssertLessThanOrEqual(queue.history.count, MarkQueue.keptSent)
        XCTAssertEqual(queue.lastSurfaced?.at, t0.addingTimeInterval(29 * 7200 + 2400))
    }

    func testUnsentMarksAreNeverDropped() {
        let queue = MarkQueue(storage: MemoryStorage())
        for dive in 0..<30 {
            let start = t0.addingTimeInterval(Double(dive) * 7200)
            _ = queue.enter(at: start, fix: nil)
            _ = queue.surface(at: start.addingTimeInterval(2400), fix: nil)
        }
        XCTAssertEqual(queue.unsent.count, 60)
    }

    func testAMarkGoesOutAsThePhoneReadsIt() throws {
        let mark = Mark(
            id: "m1", action: .surfaced, at: Date(timeIntervalSince1970: 1_798_000_000.25),
            enteredId: "e1", fix: fix)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(mark.wireJSON().utf8)) as? [String: Any])

        XCTAssertEqual(json["v"] as? Int, 1)
        XCTAssertEqual(json["id"] as? String, "m1")
        XCTAssertEqual(json["action"] as? String, "surfaced")
        XCTAssertEqual(json["at"] as? Int, 1_798_000_000_250)
        XCTAssertEqual(json["enteredId"] as? String, "e1")
        XCTAssertEqual(json["lat"] as? Double, 47.6)
        XCTAssertEqual(json["lon"] as? Double, -122.3)
        XCTAssertEqual(json["accuracyM"] as? Double, 8)
        XCTAssertEqual(json["fixAt"] as? Int, 1_797_999_990_000)
    }

    func testAMarkCarriesTheZoneItWasTappedIn() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let entered = queue.enter(at: t0, fix: nil, zone: zone)
        let surfaced = try XCTUnwrap(
            queue.surface(at: t0.addingTimeInterval(60), fix: nil, zone: zone))
        XCTAssertEqual(entered.utcOffsetSeconds, 28_800)
        XCTAssertEqual(surfaced.utcOffsetSeconds, 28_800)

        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(entered.wireJSON().utf8)) as? [String: Any])
        XCTAssertEqual(json["utcOffsetS"] as? Int, 28_800)
    }

    func testAMarkStoredBeforeZonesWereKeptStillLoads() throws {
        let storage = MemoryStorage()
        storage.data = Data(
            #"{"unsent":[{"id":"old","action":"entered","at":0}],"history":[]}"#.utf8)
        let queue = MarkQueue(storage: storage)
        XCTAssertEqual(queue.openEntered?.id, "old")
        XCTAssertNil(queue.openEntered?.utcOffsetSeconds)
        XCTAssertNil(queue.pendingSurfaceAt)
    }

    func testASurfacingBegunSurvivesARelaunchUntilItIsFinished() throws {
        let storage = MemoryStorage()
        let queue = MarkQueue(storage: storage)
        _ = queue.enter(at: t0, fix: nil)
        let tapped = t0.addingTimeInterval(2400)
        queue.beginSurface(at: tapped)

        // The app ended while it waited for a position.
        let relaunched = MarkQueue(storage: storage)
        XCTAssertEqual(relaunched.pendingSurfaceAt, tapped)
        XCTAssertNotNil(relaunched.openEntered)

        let surfaced = try XCTUnwrap(relaunched.surface(at: tapped, fix: nil))
        XCTAssertEqual(surfaced.at, tapped)
        XCTAssertNil(relaunched.pendingSurfaceAt)
        XCTAssertNil(MarkQueue(storage: storage).pendingSurfaceAt)
    }

    func testADiveClosedElsewhereIsClosedHereWithNothingToSend() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil)
        queue.confirmSent(id: entered.id)
        let closedAt = t0.addingTimeInterval(2400)

        XCTAssertTrue(queue.closeOpenWithoutMark(at: closedAt))

        XCTAssertNil(queue.openEntered)
        XCTAssertTrue(queue.unsent.isEmpty)
        let surfaced = try XCTUnwrap(queue.lastSurfaced)
        XCTAssertEqual(surfaced.at, closedAt)
        XCTAssertEqual(surfaced.enteredId, entered.id)
        // A new dive can be marked after it.
        let next = queue.enter(at: closedAt.addingTimeInterval(3600), fix: nil)
        XCTAssertNotEqual(next.id, entered.id)
    }

    func testADiveWhoseEntryHasNotReachedThePhoneIsNotClosedFromThere() {
        // What the phone reports cannot be about a dive it has not heard of.
        let queue = MarkQueue(storage: MemoryStorage())
        _ = queue.enter(at: t0, fix: nil)

        XCTAssertFalse(queue.closeOpenWithoutMark(at: t0.addingTimeInterval(2400)))
        XCTAssertNotNil(queue.openEntered)
        XCTAssertEqual(queue.unsent.count, 1)
    }

    func testClosingWithoutAMarkWhenNoDiveIsOpenDoesNothing() {
        let queue = MarkQueue(storage: MemoryStorage())
        XCTAssertFalse(queue.closeOpenWithoutMark(at: t0))
        XCTAssertNil(queue.lastSurfaced)
    }

    func testBeginningASurfacingWithNoDiveOpenDoesNothing() {
        let queue = MarkQueue(storage: MemoryStorage())
        queue.beginSurface(at: t0)
        XCTAssertNil(queue.pendingSurfaceAt)
    }

    func testAMarkWithoutAFixSendsNoPosition() throws {
        let mark = Mark(id: "m1", action: .entered, at: t0, enteredId: nil, fix: nil)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(mark.wireJSON().utf8)) as? [String: Any])
        XCTAssertNil(json["lat"])
        XCTAssertNil(json["lon"])
        XCTAssertNil(json["enteredId"])
        XCTAssertEqual(json.count, 4)
    }
}
