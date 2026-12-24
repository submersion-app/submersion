import Foundation
import HealthKit
import WatchKit

/// What keeps the watch app alive during a dive: an underwater-diving
/// workout session. While one runs, the app keeps running with the wrist
/// down, the sensors keep delivering, and the app comes back on wrist
/// raise. No restricted entitlement is involved.
///
/// Nothing is saved to Apple Health: no workout builder is ever made, so
/// ending the session leaves no workout for the phone's Health import to
/// mistake for a dive.
///
/// The watch runs one workout at a time. If another app starts one, this
/// session ends; it is never started again on its own.
@MainActor
final class DiveSession: NSObject, HKWorkoutSessionDelegate {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?

    /// Called when the system ends the session for another app's workout,
    /// or for a failure.
    var onInterrupted: (() -> Void)?

    var isRunning: Bool { session != nil }

    /// Asks once for what a workout session needs. The answer does not
    /// decide whether a session can start.
    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
    }

    /// Starts the session and turns on Water Lock where the system allows.
    /// Returns whether it started.
    @discardableResult
    func start() -> Bool {
        guard session == nil, HKHealthStore.isHealthDataAvailable() else { return false }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .underwaterDiving
        configuration.locationType = .outdoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            session.delegate = self
            session.startActivity(with: Date())
            self.session = session
            return true
        } catch {
            return false
        }
    }

    /// Ends the session the diver's own way: Surfaced, or the time limit.
    func end() {
        guard let session else { return }
        self.session = nil
        session.delegate = nil
        session.end()
    }

    // HealthKit calls its delegate on a queue of its own, so both methods
    // only pass what happened to the main actor, where the session's state
    // and the screens live. The session is named by its identity: the
    // object itself is not passed between threads.
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        let changed = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.changed(changed, to: toState) }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession, didFailWithError error: Error
    ) {
        let failed = ObjectIdentifier(workoutSession)
        Task { @MainActor in self.interrupted(failed) }
    }

    private func changed(_ changed: ObjectIdentifier, to state: HKWorkoutSessionState) {
        switch state {
        case .running:
            guard let session, ObjectIdentifier(session) == changed else { return }
            // Allowed only in the foreground during a session; ignored
            // where the watch does not offer it.
            WKInterfaceDevice.current().enableWaterLock()
        case .ended, .stopped:
            interrupted(changed)
        default:
            break
        }
    }

    /// The session ended without [end] being called.
    private func interrupted(_ ended: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == ended else { return }
        self.session = nil
        session.delegate = nil
        onInterrupted?()
    }
}
