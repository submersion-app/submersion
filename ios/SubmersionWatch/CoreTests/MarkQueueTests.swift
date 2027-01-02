import XCTest

@testable import SubmersionWatchCore

private final class MemoryStorage: MarkStorage {
    var data: Data?
    var saves = 0

    /// A queue that is stored and cannot be read: the watch has not been
    /// unlocked since it restarted.
    var unreadable = false

    func load() throws -> Data? {
        if unreadable { throw CocoaError(.fileReadNoPermission) }
        return data
    }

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
    }

    func testAPositionThatComesAfterTheSurfacingFollowsItAsASecondMark() throws {
        // The tap is sent at once; the position, when GPS has one, goes as
        // a second Surfaced for the same entry and the same moment.
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil)
        let tapped = t0.addingTimeInterval(2400)
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 7200))
        let surfaced = try XCTUnwrap(queue.surface(at: tapped, fix: nil, zone: zone))
        let late = Fix(
            point: GeoPoint(lat: 47.61, lon: -122.34), accuracyMeters: 12,
            at: tapped.addingTimeInterval(20))

        let follow = try XCTUnwrap(queue.addExitFix(late, to: surfaced))

        XCTAssertEqual(follow.action, .surfaced)
        XCTAssertEqual(follow.enteredId, entered.id)
        XCTAssertEqual(follow.at, tapped)
        XCTAssertEqual(follow.fix, late)
        XCTAssertEqual(follow.utcOffsetSeconds, 7200)
        XCTAssertNotEqual(follow.id, surfaced.id)
        XCTAssertEqual(queue.unsent.map(\.id), [entered.id, surfaced.id, follow.id])
        XCTAssertNil(queue.openEntered)
        XCTAssertEqual(queue.lastSurfaced?.at, tapped)
    }

    func testAPositionIsAddedOnlyToASurfacingThatHasNone() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil)
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(60), fix: fix))

        XCTAssertNil(queue.addExitFix(fix, to: surfaced))
        XCTAssertNil(queue.addExitFix(fix, to: entered))
        XCTAssertEqual(queue.unsent.count, 2)
    }

    func testASurfacingIsWrittenAtOnceAndSurvivesARelaunch() throws {
        // Nothing waits for a position: the app can end right after the tap.
        let storage = MemoryStorage()
        let queue = MarkQueue(storage: storage)
        _ = queue.enter(at: t0, fix: nil)
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(2400), fix: nil))

        let relaunched = MarkQueue(storage: storage)
        XCTAssertNil(relaunched.openEntered)
        XCTAssertEqual(relaunched.unsent.last, surfaced)
    }

    func testForgettingDeliveredMarksKeepsAnOpenDive() throws {
        // The watch went to another diver: the last diver's dives are not
        // this one's, but a dive still open has to be closed from here.
        let queue = MarkQueue(storage: MemoryStorage())
        let first = queue.enter(at: t0, fix: nil)
        let firstEnd = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(2400), fix: nil))
        let second = queue.enter(at: t0.addingTimeInterval(7200), fix: nil)
        for mark in [first, firstEnd, second] { queue.confirmSent(id: mark.id) }

        queue.forgetDelivered()

        XCTAssertEqual(queue.history, [second])
        XCTAssertEqual(queue.openEntered, second)
        XCTAssertNil(queue.lastSurfaced)
    }

    func testForgettingDeliveredMarksKeepsWhatIsStillToSend() throws {
        let storage = MemoryStorage()
        let queue = MarkQueue(storage: storage)
        let entered = queue.enter(at: t0, fix: nil)
        queue.confirmSent(id: entered.id)
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(2400), fix: nil))

        queue.forgetDelivered()

        XCTAssertTrue(queue.history.isEmpty)
        XCTAssertEqual(queue.unsent, [surfaced])
        XCTAssertEqual(MarkQueue(storage: storage).unsent, [surfaced])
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

    func testAMarkCarriesTheDiverTheWatchBelongedTo() throws {
        // So the phone files it under that diver, whoever the watch has
        // been handed to by the time it arrives.
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil, diverId: "a")
        let surfaced = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(60), fix: nil))
        let follow = try XCTUnwrap(queue.addExitFix(fix, to: surfaced))

        XCTAssertEqual(entered.diverId, "a")
        // A surfacing is its dive's, not whoever's the watch is by then.
        XCTAssertEqual(surfaced.diverId, "a")
        XCTAssertEqual(follow.diverId, "a")
        for mark in [entered, surfaced, follow] {
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(mark.wireJSON().utf8)) as? [String: Any])
            XCTAssertEqual(json["diverId"] as? String, "a")
        }
    }

    func testAMarkWithNoDiverNamesNone() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil)
        XCTAssertNil(entered.diverId)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(entered.wireJSON().utf8)) as? [String: Any])
        XCTAssertNil(json["diverId"])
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

    func testAMarkKnowsWhenItIsAnotherDivers() {
        let queue = MarkQueue(storage: MemoryStorage())
        let mark = queue.enter(at: t0, fix: nil, diverId: "a")

        XCTAssertTrue(mark.isOfAnotherDiver(than: "b"))
        XCTAssertFalse(mark.isOfAnotherDiver(than: "a"))
        // With no diver named on either side there is nothing to tell
        // apart, so the mark is taken as this diver's.
        XCTAssertFalse(mark.isOfAnotherDiver(than: nil))
        let unnamed = Mark(id: "m", action: .entered, at: t0, enteredId: nil, fix: nil)
        XCTAssertFalse(unnamed.isOfAnotherDiver(than: "b"))
    }

    func testForgettingKeepsTheMarksOfTheDiverTheWatchBelongsTo() throws {
        // A's Surfaced was still on its way when the watch went to B, so it
        // is confirmed after the hand-over. It is not kept for B to see.
        let queue = MarkQueue(storage: MemoryStorage())
        let first = queue.enter(at: t0, fix: nil, diverId: "a")
        let firstEnd = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(2400), fix: nil))
        let second = queue.enter(at: t0.addingTimeInterval(7200), fix: nil, diverId: "b")
        let secondEnd = try XCTUnwrap(queue.surface(at: t0.addingTimeInterval(9600), fix: nil))
        for mark in [first, firstEnd, second, secondEnd] { queue.confirmSent(id: mark.id) }

        queue.forgetDelivered(keepingMarksOf: "b")

        XCTAssertEqual(queue.history, [second, secondEnd])
        XCTAssertEqual(queue.lastSurfaced, secondEnd)
    }

    func testAMarkThatNamesNoDiverIsKeptForWhoeverHasTheWatch() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        let entered = queue.enter(at: t0, fix: nil)
        queue.confirmSent(id: entered.id)

        queue.forgetDelivered(keepingMarksOf: "b")

        XCTAssertEqual(queue.history, [entered])
    }

    func testAnotherDiversEntryIsNotOfferedAsTheEntryPoint() throws {
        let queue = MarkQueue(storage: MemoryStorage())
        _ = queue.enter(at: t0, fix: fix, diverId: "a")

        XCTAssertEqual(queue.entryPoint(for: "a"), fix.point)
        XCTAssertNil(queue.entryPoint(for: "b"))
        // A state that names no diver cannot rule the entry out.
        XCTAssertEqual(queue.entryPoint(for: nil), fix.point)
    }

    func testAQueueThatCannotBeReadYetIsNotWrittenOver() throws {
        // The watch restarted with a mark still to send, and the app is
        // started before the watch is unlocked: the file is there and
        // cannot be read. Taken for an empty queue, the next save would
        // write over the mark.
        let storage = MemoryStorage()
        let waiting = MarkQueue(storage: storage).enter(at: t0, fix: nil)
        let saved = storage.saves
        storage.unreadable = true

        let queue = MarkQueue(storage: storage)
        XCTAssertTrue(queue.unsent.isEmpty)
        queue.forgetDelivered()
        queue.confirmSent(id: "unknown")
        XCTAssertEqual(storage.saves, saved)

        // Once it can be read, the marks are all there again.
        storage.unreadable = false
        XCTAssertEqual(queue.unsent, [waiting])
        XCTAssertEqual(queue.openEntered, waiting)
    }

    func testMarksMadeBeforeTheQueueCouldBeReadFollowTheStoredOnes() throws {
        let storage = MemoryStorage()
        let first = MarkQueue(storage: storage)
        let earlier = first.enter(at: t0, fix: nil)
        let earlierEnd = try XCTUnwrap(first.surface(at: t0.addingTimeInterval(2400), fix: nil))
        storage.unreadable = true

        let queue = MarkQueue(storage: storage)
        let later = queue.enter(at: t0.addingTimeInterval(7200), fix: nil)
        storage.unreadable = false

        XCTAssertEqual(queue.unsent, [earlier, earlierEnd, later])
        // And they are stored together, for the next launch.
        XCTAssertEqual(MarkQueue(storage: storage).unsent, [earlier, earlierEnd, later])
    }
}
