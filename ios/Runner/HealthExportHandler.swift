import Flutter
import HealthKit
import UIKit

/// Saves dives to Apple Health as Underwater Diving workouts (issue #2931).
///
/// Methods (channel: app.submersion/health_export):
///   - isAvailable() -> Bool            HealthKit, on iOS 17 or later
///   - requestAuthorization() -> Bool   true when workouts may be saved
///   - canSave() -> Bool                the same, without asking
///   - saveDive(Dictionary) -> String   the saved workout's UUID
///       diveId       String, the workout's sync identifier
///       start, end   epoch milliseconds
///       syncVersion  the dive's last-modified epoch milliseconds
///       depth, temperature, heartRate
///                    { offsets: Int32 seconds from start, values: Float64 }
///                    in metres, degrees Celsius and beats per minute
///   - deleteDive({diveId}) -> Bool     true when a workout was deleted
///
/// Errors: notAuthorized, unavailable, invalidArguments, saveFailed.
///
/// The `health` plugin reads; this writes, because the plugin saves a bare
/// workout with no metadata and samples that are not associated with it.
/// Here the workout is built with HKWorkoutBuilder, so its series belong to
/// it and Fitness draws them, and it carries the dive id as its sync
/// identifier.
///
/// A dive saved again replaces its earlier workout, series included: the new
/// workout is built first, and the earlier ones are deleted only once it is
/// saved, so a failed save leaves the dive's last workout in place. If the
/// earlier ones cannot be deleted yet, the save fails, and the next save of
/// the same version finds the new workout and only retries the deletes. A builder
/// that fails is discarded, so the samples it took do not linger in Health
/// unassociated. When Health already holds a newer version of the dive
/// (saved from another of the diver's devices), that one is kept and nothing
/// is written.
///
/// The Underwater Diving activity type is iOS 17's, so below that there is
/// nothing to save to and the channel reports Health unavailable. If
/// HealthKit will not let this app share depth or water temperature, the
/// workout is saved with the series it may share.
/// Optional activeKilocalories is one interval sample on this builder,
/// never a standalone workout or a second write of the workout total.
class HealthExportHandler: NSObject {
    private let channel: FlutterMethodChannel
    private lazy var store = HKHealthStore()

    /// Samples per builder call, so a long profile is not one huge message
    /// to the Health daemon.
    private static let batchSize = 1000

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(
            name: "app.submersion/health_export",
            binaryMessenger: messenger
        )
        super.init()
        channel.setMethodCallHandler(handle)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isAvailable":
            result(Self.canSaveDives)
        case "requestAuthorization":
            requestAuthorization(result: result)
        case "canSave":
            result(Self.canSaveDives && canShare(Self.workoutType))
        case "saveDive":
            guard let args = call.arguments as? [String: Any] else {
                result(Self.error("invalidArguments", "saveDive takes a map"))
                return
            }
            Task { await self.saveDive(args, result: result) }
        case "deleteDive":
            guard let args = call.arguments as? [String: Any],
                  let diveId = args["diveId"] as? String
            else {
                result(Self.error("invalidArguments", "deleteDive takes a diveId"))
                return
            }
            Task { await self.deleteDive(diveId, result: result) }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Types

    private static let workoutType = HKObjectType.workoutType()

    /// HealthKit is there, and new enough to hold a dive.
    private static var canSaveDives: Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        if #available(iOS 17.0, *) { return true }
        return false
    }

    private static let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!

    private static var heartRateType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .heartRate)
    }

    private static var depthType: HKQuantityType? {
        if #available(iOS 16.0, *) {
            return HKQuantityType.quantityType(forIdentifier: .underwaterDepth)
        }
        return nil
    }

    private static var temperatureType: HKQuantityType? {
        if #available(iOS 16.0, *) {
            return HKQuantityType.quantityType(forIdentifier: .waterTemperature)
        }
        return nil
    }

    /// Always shareable by any app with the HealthKit entitlement.
    private static var coreShareTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = [workoutType, energyType]
        if let heartRate = heartRateType { types.insert(heartRate) }
        return types
    }

    /// The dive series, which an app may not be allowed to share.
    private static var diveSeriesTypes: Set<HKSampleType> {
        Set([depthType, temperatureType].compactMap { $0 })
    }

    /// Every series type a dive's workout may carry, for deleting them.
    private static var seriesTypes: [HKQuantityType] {
        [depthType, temperatureType, heartRateType, energyType].compactMap { $0 }
    }

    // MARK: - Authorization

    private func requestAuthorization(result: @escaping FlutterResult) {
        guard Self.canSaveDives else {
            result(false)
            return
        }
        let finish: (Bool, Error?) -> Void = { [weak self] _, _ in
            let granted = self?.store.authorizationStatus(for: Self.workoutType)
                == .sharingAuthorized
            DispatchQueue.main.async { result(granted) }
        }
        // HealthKit refuses a type the app may not share in one of two ways:
        // it raises an Objective-C exception, which Swift cannot catch, or it
        // fails the request with an error before asking the diver anything.
        // The dive series go in one guarded request; if it is refused either
        // way, the core types are asked for alone.
        let askCore: () -> Void = { [weak self] in
            guard let self = self else {
                finish(false, nil)
                return
            }
            self.store.requestAuthorization(
                toShare: Self.coreShareTypes, read: nil, completion: finish)
        }
        let afterAll: (Bool, Error?) -> Void = { [weak self] success, error in
            let refused = error != nil || !success
            if refused,
               self?.store.authorizationStatus(for: Self.workoutType) == .notDetermined {
                askCore()
            } else {
                finish(success, error)
            }
        }
        let all = Self.coreShareTypes.union(Self.diveSeriesTypes)
        let raised = SMCatchException {
            self.store.requestAuthorization(toShare: all, read: nil, completion: afterAll)
        }
        if raised != nil {
            askCore()
        }
    }

    private func canShare(_ type: HKObjectType) -> Bool {
        store.authorizationStatus(for: type) == .sharingAuthorized
    }

    // A denied optional series is a per-dive failure. Only losing workout
    // permission should stop the sweep.
    static func permissionError(workouts: Bool, energy: Bool, needsEnergy: Bool) -> String? {
        if !workouts { return "notAuthorized" }
        return needsEnergy && !energy ? "energyNotAuthorized" : nil
    }

    // A save can outlive its local receipt. Bind retries to the actual
    // calorie value, including the transition to a workout without energy.
    private static let kcalKey = "SubmersionActiveKilocalories"

    static func matchesEnergy(saved: NSNumber?, hasSample: Bool, requested: NSNumber?) -> Bool {
        hasSample == (requested != nil) && saved == requested
    }

    // MARK: - Save

    private func saveDive(_ args: [String: Any], result: @escaping FlutterResult) async {
        guard #available(iOS 17.0, *) else {
            reply(result, Self.error("unavailable", nil))
            return
        }
        await saveDive17(args, result: result)
    }

    @available(iOS 17.0, *)
    private func saveDive17(_ args: [String: Any], result: @escaping FlutterResult) async {
        guard let diveId = args["diveId"] as? String,
              let startMillis = (args["start"] as? NSNumber)?.doubleValue,
              let endMillis = (args["end"] as? NSNumber)?.doubleValue,
              let syncVersion = (args["syncVersion"] as? NSNumber)?.int64Value,
              endMillis > startMillis
        else {
            reply(result, Self.error("invalidArguments", "Incomplete dive"))
            return
        }
        guard Self.canSaveDives else {
            reply(result, Self.error("unavailable", nil))
            return
        }
        let requested = args["activeKilocalories"] as? NSNumber
        if let code = Self.permissionError(workouts: canShare(Self.workoutType),
                                           energy: canShare(Self.energyType),
                                           needsEnergy: requested != nil) {
            reply(result, Self.error(code, nil))
            return
        }
        let start = Date(timeIntervalSince1970: startMillis / 1000)
        let end = Date(timeIntervalSince1970: endMillis / 1000)

        do {
            let existing = try await ownWorkouts(diveId: diveId)
            if let newer = existing.first(where: { Self.syncVersion(of: $0) > syncVersion }) {
                reply(result, newer.uuid.uuidString)
                return
            }

            if !canShare(Self.energyType),
               existing.contains(where: { seriesTypes(of: $0).contains(Self.energyType) }) {
                throw Self.seriesNotDeleted
            }

            // A workout of this version is already there when an earlier
            // save could not delete the workouts it replaced: keep it, and
            // only try those deletes again.
            let workout: HKWorkout
            if let same = existing.first(where: { Self.syncVersion(of: $0) == syncVersion }) {
                guard Self.matchesEnergy(saved: same.metadata?[Self.kcalKey] as? NSNumber,
                                         hasSample: seriesTypes(of: same).contains(Self.energyType),
                                         requested: requested) else {
                    reply(result, Self.error("energyVersionConflict", nil))
                    return
                }
                workout = same
            } else {
                workout = try await build(
                    diveId: diveId, syncVersion: syncVersion, start: start, end: end, args: args)
            }

            // Saved: only now do the earlier workouts go. If Health will not
            // delete them yet, the save fails, so the dive keeps its earlier
            // record and the next sweep tries again.
            // Sync replacement can remove the old workout immediately. Keep
            // cleaning its series, but never delete an already-removed UUID.
            try await delete(existing.filter { $0.uuid != workout.uuid }, diveId: diveId)
            if requested == nil && canShare(Self.energyType) {
                try await removeEnergy(diveId)
            }
            reply(result, workout.uuid.uuidString)
        } catch {
            let code = Self.code(for: error)
            let optionalDenied = code == "notAuthorized" && canShare(Self.workoutType)
            reply(result, Self.error(optionalDenied ? "seriesDenied" : code, error.localizedDescription))
        }
    }

    /// Builds and saves the dive's workout with its series. On any failure
    /// the builder is discarded, which removes the samples it already saved.
    @available(iOS 17.0, *)
    private func build(
        diveId: String, syncVersion: Int64, start: Date, end: Date, args: [String: Any]
    ) async throws -> HKWorkout {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .underwaterDiving
        configuration.locationType = .outdoor
        let builder = HKWorkoutBuilder(
            healthStore: store, configuration: configuration, device: .local())

        do {
            try await call { builder.beginCollection(withStart: start, completion: $0) }
            var written: [String] = []
            if let kcal = args["activeKilocalories"] as? NSNumber {
                guard canShare(Self.energyType) else { throw Self.seriesNotDeleted }
                guard let energy = Self.energySample(kcal.doubleValue, start: start, end: end,
                                                    diveId: diveId, version: syncVersion)
                else { throw Self.failure }
                // A failed add must not advance the export receipt.
                try await call { builder.add([energy], completion: $0) }
                written.append(Self.energyType.identifier)
            }
            for (type, unit, key) in seriesSpecs() {
                let samples = Self.samples(
                    args[key], type: type, unit: unit, start: start, end: end)
                guard !samples.isEmpty, canShare(type) else { continue }
                for batch in stride(from: 0, to: samples.count, by: Self.batchSize) {
                    let slice = Array(samples[batch..<min(batch + Self.batchSize, samples.count)])
                    // A refused series must not lose the workout.
                    if (try? await call { builder.add(slice, completion: $0) }) != nil,
                       !written.contains(type.identifier) {
                        written.append(type.identifier)
                    }
                }
            }
            var metadata: [String: Any] = [
                HKMetadataKeySyncIdentifier: diveId,
                HKMetadataKeySyncVersion: NSNumber(value: syncVersion),
                HKMetadataKeyExternalUUID: diveId,
                HKMetadataKeyIndoorWorkout: false,
                Self.seriesMetadataKey: written.joined(separator: ","),
            ]
            metadata[Self.kcalKey] = args["activeKilocalories"]
            try await call { builder.addMetadata(metadata, completion: $0) }
            try await call { builder.endCollection(withEnd: end, completion: $0) }
            let workout: HKWorkout? = try await withCheckedThrowingContinuation { continuation in
                builder.finishWorkout { workout, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: workout)
                    }
                }
            }
            guard let workout = workout else { throw Self.noWorkout }
            return workout
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    private static func energyID(_ diveId: String) -> String {
        "submersion.activeEnergy." + diveId
    }

    static func energySample(_ kcal: Double, start: Date, end: Date,
                             diveId: String, version: Int64) -> HKQuantitySample? {
        guard kcal.isFinite, kcal > 0, end > start else { return nil }
        // HealthKit can replace the workout before we delete its old series.
        // Give the energy sample its own stable identity across retries.
        return HKQuantitySample(
            type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
            start: start, end: end, metadata: [
                HKMetadataKeySyncIdentifier: energyID(diveId),
                HKMetadataKeySyncVersion: NSNumber(value: version),
            ])
    }

    private func seriesSpecs() -> [(HKQuantityType, HKUnit, String)] {
        var specs: [(HKQuantityType, HKUnit, String)] = []
        if let depth = Self.depthType { specs.append((depth, .meter(), "depth")) }
        if let temperature = Self.temperatureType {
            specs.append((temperature, .degreeCelsius(), "temperature"))
        }
        if let heartRate = Self.heartRateType {
            specs.append((heartRate, HKUnit.count().unitDivided(by: .minute()), "heartRate"))
        }
        return specs
    }

    /// One instantaneous sample per reading, inside the workout.
    private static func samples(
        _ raw: Any?, type: HKQuantityType, unit: HKUnit, start: Date, end: Date
    ) -> [HKQuantitySample] {
        guard let series = raw as? [String: Any],
              let offsets = (series["offsets"] as? FlutterStandardTypedData)?.data,
              let values = (series["values"] as? FlutterStandardTypedData)?.data
        else { return [] }
        let seconds: [Int32] = offsets.withUnsafeBytes { Array($0.bindMemory(to: Int32.self)) }
        let readings: [Float64] = values.withUnsafeBytes { Array($0.bindMemory(to: Float64.self)) }
        var samples: [HKQuantitySample] = []
        samples.reserveCapacity(min(seconds.count, readings.count))
        for (offset, value) in zip(seconds, readings) {
            let at = start.addingTimeInterval(TimeInterval(offset))
            guard at >= start, at <= end, value.isFinite else { continue }
            samples.append(HKQuantitySample(
                type: type,
                quantity: HKQuantity(unit: unit, doubleValue: value),
                start: at,
                end: at))
        }
        return samples
    }

    // MARK: - Delete

    private func deleteDive(_ diveId: String, result: @escaping FlutterResult) async {
        guard HKHealthStore.isHealthDataAvailable() else {
            reply(result, false)
            return
        }
        do {
            let existing = try await ownWorkouts(diveId: diveId)
            let needsEnergy = existing.isEmpty || existing.contains {
                seriesTypes(of: $0).contains(Self.energyType)
            }
            if let code = Self.permissionError(workouts: canShare(Self.workoutType),
                                               energy: canShare(Self.energyType),
                                               needsEnergy: needsEnergy) {
                reply(result, Self.error(code, nil))
                return
            }
            try await delete(existing, diveId: diveId)
            if needsEnergy || canShare(Self.energyType) { try await removeEnergy(diveId) }
            reply(result, !existing.isEmpty)
        } catch {
            let code = Self.code(for: error)
            let optionalDenied = code == "notAuthorized" && canShare(Self.workoutType)
            reply(result, Self.error(optionalDenied ? "seriesDenied" : code, error.localizedDescription))
        }
    }

    /// The workouts this app saved for [diveId]: only this app's own, so a
    /// workout the diver's watch recorded is never touched.
    private func ownWorkouts(diveId: String) async throws -> [HKWorkout] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [diveId]),
            HKQuery.predicateForObjects(from: HKSource.default()),
        ])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: Self.workoutType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
                }
            }
            store.execute(query)
        }
    }

    /// Deletes [workouts] and the series associated with them, which
    /// deleting a workout alone leaves behind. A workout whose series cannot
    /// all be deleted (one fails, or sharing one was since withdrawn) is kept,
    /// and this throws, so the dive's record stays and a later run tries
    /// again rather than leaving the series behind unassociated.
    private func delete(_ workouts: [HKWorkout], diveId: String) async throws {
        guard !workouts.isEmpty else { return }
        for workout in workouts {
            for type in seriesTypes(of: workout) {
                guard canShare(type) else { throw Self.seriesNotDeleted }
                do {
                    try await callCounting {
                        self.store.deleteObjects(
                            of: type,
                            predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
                                HKQuery.predicateForObjects(from: workout),
                                HKQuery.predicateForObjects(from: HKSource.default()),
                            ]),
                            withCompletion: $0)
                    }
                } catch let error as HKError where error.code == .errorNoData {
                    // None of this series is left (the diver deleted it in
                    // the Health app): nothing to leave behind.
                }
            }
        }
        let ids = Set(workouts.map { $0.uuid })
        let remaining = try await ownWorkouts(diveId: diveId).filter { ids.contains($0.uuid) }
        if !remaining.isEmpty {
            try await call { store.delete(remaining, withCompletion: $0) }
        }
    }

    // HealthKit may leave quantities behind without the replaced workout.
    // Never match on the time interval: a Watch may have recorded it too.
    private func removeEnergy(_ diveId: String) async throws {
        // A missing workout does not prove Health deleted its samples.
        guard canShare(Self.energyType) else { throw Self.seriesNotDeleted }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                        allowedValues: [Self.energyID(diveId)]),
        ])
        do {
            try await callCounting {
                store.deleteObjects(of: Self.energyType, predicate: predicate, withCompletion: $0)
            }
        } catch let error as HKError where error.code == .errorNoData {
            // Already removed with the associated series.
        }
    }

    /// The series [workout] was saved with, as its metadata lists them. A
    /// workout without the list may carry any series this app shares now.
    private func seriesTypes(of workout: HKWorkout) -> [HKQuantityType] {
        guard let listed = workout.metadata?[Self.seriesMetadataKey] as? String else {
            return Self.seriesTypes.filter(canShare)
        }
        return listed.split(separator: ",").compactMap {
            HKQuantityType.quantityType(
                forIdentifier: HKQuantityTypeIdentifier(rawValue: String($0)))
        }
    }

    // MARK: - Helpers

    private static func syncVersion(of workout: HKWorkout) -> Int64 {
        (workout.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.int64Value ?? 0
    }

    private func call(_ body: (@escaping @Sendable (Bool, Error?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            body { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: Self.failure)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func callCounting(
        _ body: (@escaping @Sendable (Bool, Int, Error?) -> Void) -> Void
    ) async throws {
        try await call { done in body { success, _, error in done(success, error) } }
    }

    private static let failure = NSError(
        domain: "app.submersion.health_export", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "HealthKit reported failure"])

    private static let seriesNotDeleted = NSError(
        domain: "app.submersion.health_export", code: 3,
        userInfo: [NSLocalizedDescriptionKey: "The workout's series could not all be deleted"])

    /// Workout metadata listing the series saved with it, comma-separated
    /// quantity type identifiers.
    private static let seriesMetadataKey = "SubmersionSeriesTypes"

    private static let noWorkout = NSError(
        domain: "app.submersion.health_export", code: 2,
        userInfo: [NSLocalizedDescriptionKey: "No workout was saved"])

    private static func code(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == HKErrorDomain,
           nsError.code == HKError.Code.errorAuthorizationDenied.rawValue
            || nsError.code == HKError.Code.errorAuthorizationNotDetermined.rawValue {
            return "notAuthorized"
        }
        return "saveFailed"
    }

    private static func error(_ code: String, _ message: String?) -> FlutterError {
        FlutterError(code: code, message: message, details: nil)
    }

    private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
        DispatchQueue.main.async { result(value) }
    }
}
