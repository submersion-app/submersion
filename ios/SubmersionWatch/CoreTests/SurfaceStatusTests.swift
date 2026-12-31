import XCTest

@testable import SubmersionWatchCore

final class SurfaceStatusTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func state(
        enabled: Bool = true, computed: Double, inWater: Double? = nil, surfaced: Double? = nil,
        noFlyUntil: Double? = nil, preset: NoFlyPreset = .standard, diver: String? = nil
    ) -> PhoneState {
        PhoneState(
            enabled: enabled, diverName: "Alex", computedAt: at(computed),
            inWaterSince: inWater.map(at), lastSurfacedAt: surfaced.map(at),
            noFlyUntil: noFlyUntil.map(at), noFlyCategory: nil, noFlyPreset: preset,
            distanceUnit: .kilometers, timeFormat: .h24, sitesHash: "", diverId: diver)
    }

    private func entered(_ minutes: Double, diver: String? = nil) -> Mark {
        Mark(
            id: "e\(minutes)", action: .entered, at: at(minutes), enteredId: nil, fix: nil,
            diverId: diver)
    }

    private func surfaced(_ minutes: Double, diver: String? = nil) -> Mark {
        Mark(
            id: "s\(minutes)", action: .surfaced, at: at(minutes), enteredId: "e", fix: nil,
            diverId: diver)
    }

    private func resolve(
        _ state: PhoneState?, entered: Mark? = nil, surfaced: Mark? = nil, now: Double
    ) -> SurfaceStatus {
        SurfaceStatus.resolve(state: state, lastEntered: entered, lastSurfaced: surfaced, now: at(now))
    }

    func testNoStateIsNotLinked() {
        XCTAssertEqual(resolve(nil, now: 0), .notLinked)
    }

    func testALinkTurnedOffIsNotLinked() {
        XCTAssertEqual(resolve(state(enabled: false, computed: 0, surfaced: -30), now: 0), .notLinked)
    }

    func testThePhonesOpenDiveIsInTheWater() {
        XCTAssertEqual(resolve(state(computed: 0, inWater: -10), now: 5), .inWater(since: at(-10)))
    }

    func testThePhonesSurfacingAndDeadline() {
        let status = resolve(state(computed: 0, surfaced: -30, noFlyUntil: 600), now: 5)
        XCTAssertEqual(
            status, .surface(since: at(-30), noFly: NoFlyLine(until: at(600), estimated: false)))
    }

    func testADeadlineThatHasPassedIsOkToFly() {
        let status = resolve(state(computed: 0, surfaced: -900, noFlyUntil: -1), now: 5)
        XCTAssertEqual(status, .surface(since: at(-900), noFly: nil))
    }

    func testNothingInTwoDaysIsIdle() {
        XCTAssertEqual(resolve(state(computed: 0, surfaced: -49 * 60), now: 5), .idle)
        XCTAssertEqual(resolve(state(computed: 0), now: 5), .idle)
    }

    func testARunningDeadlineKeepsAnOldSurfacingOnScreen() {
        // Strict preset after a deco dive: 48 hours.
        let status = resolve(state(computed: 0, surfaced: -47 * 60, noFlyUntil: 60), now: 5)
        XCTAssertEqual(
            status, .surface(since: at(-47 * 60), noFly: NoFlyLine(until: at(60), estimated: false)))
    }

    func testTheWatchsOwnEntryIsInTheWaterBeforeThePhoneHears() {
        // The phone's state is older than the tap.
        XCTAssertEqual(
            resolve(state(computed: -60, surfaced: -300), entered: entered(-10), now: 0),
            .inWater(since: at(-10)))
    }

    func testAPhoneStateComputedLaterStillHasNotSeenAQueuedEntry() {
        // The phone pushed for another reason; the mark is still on its way.
        XCTAssertEqual(
            resolve(state(computed: -2, surfaced: -300), entered: entered(-10), now: 0),
            .inWater(since: at(-10)))
    }

    func testThePhoneClosingTheWatchsDiveEndsIt() {
        // Surfaced was tapped on the phone, after the watch's entry.
        let status = resolve(
            state(computed: 0, surfaced: -1, noFlyUntil: 1439), entered: entered(-40), now: 1)
        XCTAssertEqual(
            status, .surface(since: at(-1), noFly: NoFlyLine(until: at(1439), estimated: false)))
    }

    func testTheWatchsOwnSurfacingCountsFromTheTapWithAnEstimate() {
        let status = resolve(
            state(computed: -120), entered: entered(-50), surfaced: surfaced(-5), now: 0)
        XCTAssertEqual(
            status,
            .surface(since: at(-5), noFly: NoFlyLine(until: at(-5 + 24 * 60), estimated: true)))
    }

    func testTheEstimateUsesTheStrictPreset() {
        let status = resolve(
            state(computed: -120, preset: .strict), entered: entered(-50), surfaced: surfaced(-5),
            now: 0)
        XCTAssertEqual(
            status,
            .surface(since: at(-5), noFly: NoFlyLine(until: at(-5 + 48 * 60), estimated: true)))
    }

    func testAnEarlierDeadlineFromThePhoneNeverShortensTheEstimate() {
        // An older deco dive on strict still has longer to run than this one.
        let status = resolve(
            state(computed: -120, surfaced: -600, noFlyUntil: 2500), entered: entered(-50),
            surfaced: surfaced(-5), now: 0)
        XCTAssertEqual(
            status, .surface(since: at(-5), noFly: NoFlyLine(until: at(2500), estimated: true)))
    }

    func testThePhonesAnswerReplacesTheEstimate() {
        // The phone has the dive: its surfacing matches the tap.
        let status = resolve(
            state(computed: 1, surfaced: -5, noFlyUntil: 715), entered: entered(-50),
            surfaced: surfaced(-5), now: 2)
        XCTAssertEqual(
            status, .surface(since: at(-5), noFly: NoFlyLine(until: at(715), estimated: false)))
    }

    func testALoggedDiveThatEndedBeforeTheTapStillReplacesTheEstimate() {
        // The computer surfaced seven minutes before the diver tapped, and
        // its download is what the phone now reports.
        let status = resolve(
            state(computed: 60, surfaced: -12, noFlyUntil: 715), entered: entered(-50),
            surfaced: surfaced(-5), now: 61)
        XCTAssertEqual(
            status, .surface(since: at(-12), noFly: NoFlyLine(until: at(715), estimated: false)))
    }

    func testASurfacedTapLongAfterThePhoneClosedTheDiveKeepsThePhonesAnswer() {
        // Surfaced was forgotten; the phone closed the dive the day before.
        let status = resolve(
            state(computed: -600, surfaced: -1400, noFlyUntil: 40), entered: entered(-1440),
            surfaced: surfaced(-1), now: 0)
        XCTAssertEqual(
            status, .surface(since: at(-1400), noFly: NoFlyLine(until: at(40), estimated: false)))
    }

    func testWithNoEntryKeptTheSurfacingIsMatchedByItsOwnTime() {
        let has = resolve(
            state(computed: 1, surfaced: -6, noFlyUntil: 715), surfaced: surfaced(-5), now: 2)
        XCTAssertEqual(
            has, .surface(since: at(-6), noFly: NoFlyLine(until: at(715), estimated: false)))
        let hasNot = resolve(
            state(computed: 1, surfaced: -12, noFlyUntil: 715), surfaced: surfaced(-5), now: 2)
        XCTAssertEqual(
            hasNot,
            .surface(since: at(-5), noFly: NoFlyLine(until: at(-5 + 24 * 60), estimated: true)))
    }

    func testTheWatchsOpenDiveIsClosedOnThePhoneFromItsSurfacing() {
        let open = entered(-40)
        XCTAssertEqual(
            SurfaceStatus.closedOnPhoneAt(state: state(computed: 0, surfaced: -1), open: open),
            at(-1))
        // Still open there, an older surfacing, the link off, or no state.
        XCTAssertNil(
            SurfaceStatus.closedOnPhoneAt(state: state(computed: 0, inWater: -39), open: open))
        XCTAssertNil(
            SurfaceStatus.closedOnPhoneAt(state: state(computed: 0, surfaced: -300), open: open))
        XCTAssertNil(
            SurfaceStatus.closedOnPhoneAt(
                state: state(enabled: false, computed: 0, surfaced: -1), open: open))
        XCTAssertNil(SurfaceStatus.closedOnPhoneAt(state: nil, open: open))
    }

    func testADeadlineWithNoSurfacingIsStillShown() {
        // The phone can count a dive toward no-fly without having an end
        // to give for it: the wait is shown all the same.
        XCTAssertEqual(
            resolve(state(computed: 0, noFlyUntil: 600), now: 5),
            .noFlyOnly(NoFlyLine(until: at(600), estimated: false)))
        // One that has passed leaves nothing to show.
        XCTAssertEqual(resolve(state(computed: 0, noFlyUntil: -1), now: 5), .idle)
    }

    func testAStateFromBeforeTheEntryCannotCloseTheDive() {
        // A downloaded dive whose computer runs ahead of the real time ends
        // "after" the entry, in a state worked out before the diver went in.
        let open = entered(-10)
        let stale = state(computed: -60, surfaced: 30, noFlyUntil: 700)
        XCTAssertNil(SurfaceStatus.closedOnPhoneAt(state: stale, open: open))
        XCTAssertEqual(resolve(stale, entered: open, now: 0), .inWater(since: at(-10)))
    }

    func testAStateFromBeforeTheEntryDoesNotAnswerForItsSurfacing() {
        let stale = state(computed: -60, surfaced: 30, noFlyUntil: 700)
        let status = resolve(stale, entered: entered(-50), surfaced: surfaced(-5), now: 0)
        XCTAssertEqual(
            status,
            .surface(since: at(-5), noFly: NoFlyLine(until: at(-5 + 24 * 60), estimated: true)))
    }

    func testAPhoneStateThatHasNotSeenTheSurfacingKeepsTheEstimate() {
        let status = resolve(
            state(computed: 1, surfaced: -300, noFlyUntil: 400), entered: entered(-50),
            surfaced: surfaced(-5), now: 2)
        XCTAssertEqual(
            status,
            .surface(since: at(-5), noFly: NoFlyLine(until: at(-5 + 24 * 60), estimated: true)))
    }

    func testANewDiveOnThePhoneAfterTheWatchsSurfacingIsInTheWater() {
        let status = resolve(
            state(computed: 30, inWater: 20), entered: entered(-50), surfaced: surfaced(-5), now: 31)
        XCTAssertEqual(status, .inWater(since: at(20)))
    }

    func testAnOldOwnSurfacingWithItsEstimateRunOutIsIdle() {
        let status = resolve(
            state(computed: -4000), entered: entered(-3050), surfaced: surfaced(-3000), now: 0)
        XCTAssertEqual(status, .idle)
    }

    func testASecondEntryAfterASurfacingIsInTheWaterAgain() {
        XCTAssertEqual(
            resolve(state(computed: -200), entered: entered(-10), surfaced: surfaced(-60), now: 0),
            .inWater(since: at(-10)))
    }

    func testAStateAboutAnotherDiverCannotCloseTheDive() {
        // The watch went from A to B while A's dive was open. B's last
        // dive ended after A went in, and that is not A's dive ending.
        let open = entered(0, diver: "a")
        XCTAssertNil(
            SurfaceStatus.closedOnPhoneAt(
                state: state(computed: 60, surfaced: 30, diver: "b"), open: open))
        XCTAssertEqual(
            SurfaceStatus.closedOnPhoneAt(
                state: state(computed: 60, surfaced: 30, diver: "a"), open: open),
            at(30))
    }

    func testAnotherDiversOpenDiveStaysInTheWater() {
        // Kept on screen, so it can still be closed from the watch.
        XCTAssertEqual(
            resolve(
                state(computed: 60, surfaced: 30, diver: "b"), entered: entered(0, diver: "a"),
                now: 61),
            .inWater(since: at(0)))
    }

    func testAnotherDiversSurfacingIsNotShown() {
        // A's Surfaced had not reached the phone when the watch went to B.
        // B is shown the phone's answer for B, not A's surface interval.
        let lastDivers = (entered(0, diver: "a"), surfaced(40, diver: "a"))
        XCTAssertEqual(
            resolve(
                state(computed: 60, diver: "b"), entered: lastDivers.0, surfaced: lastDivers.1,
                now: 61),
            .idle)
        XCTAssertEqual(
            resolve(
                state(computed: 60, surfaced: -600, noFlyUntil: 600, diver: "b"),
                entered: lastDivers.0, surfaced: lastDivers.1, now: 61),
            .surface(since: at(-600), noFly: NoFlyLine(until: at(600), estimated: false)))
    }

    func testADiveOpenOnThePhoneAloneIsTheOneTheButtonCloses() {
        // Entered water was tapped on the phone. The watch has no entry of
        // its own, and its button still has to close that dive.
        XCTAssertEqual(
            SurfaceStatus.phonesOpenDive(status: .inWater(since: at(0)), ownOpen: nil), at(0))
        // The watch's own dive is closed as it always was.
        XCTAssertNil(
            SurfaceStatus.phonesOpenDive(status: .inWater(since: at(0)), ownOpen: entered(0)))
        XCTAssertNil(SurfaceStatus.phonesOpenDive(status: .idle, ownOpen: nil))
    }
}
