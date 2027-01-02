import Flutter
import HealthKit
import UIKit

/// Saves dives to Apple Health as Underwater Diving workouts (issue #2931).
///
/// Methods (channel: app.submersion/health_export):
///   - isAvailable() -> Bool            HealthKit, on iOS 17 or later
///   - requestAuthorization() -> Bool   true when workouts may be saved
///   - canSave() -> Bool                the same, without asking
///   - canSaveEnergy() -> Bool          true when active energy may be saved
///   - saveDive(Dictionary) -> Dictionary
///                    the workout Health now has for the dive: its uuid,
///                    holdsEnergy, and activeKilocalories when it has them
///       diveId       String, the workout's sync identifier
///       start, end   epoch milliseconds
///       syncVersion  the workout's version, at least the dive's own
///       diveVersion  the dive's last-modified epoch milliseconds
///       energyOmitted  true when the dive has calories this app may not
///                    share, so energy already in Health is left alone
///       depth, temperature, heartRate
///                    { offsets: Int32 seconds from start, values: Float64 }
///                    in metres, degrees Celsius and beats per minute
///   - deleteDive({diveId, mayHoldEnergy}) -> Bool
///                                      true when a workout was deleted
///
/// Errors: notAuthorized, energyNotAuthorized, energyVersionConflict (its
/// details are the version Health holds), seriesDenied, unavailable,
/// invalidArguments, saveFailed.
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
/// is written. A calorie correction raises only the workout's version, so a
/// newer workout of the same dive version with other calories is a conflict
/// to resolve, not a newer dive.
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
        case "canSaveEnergy":
            result(Self.canSaveDives && canShare(Self.energyType))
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
            let mayHoldEnergy = args["mayHoldEnergy"] as? Bool ?? true
            Task {
                await self.deleteDive(diveId, mayHoldEnergy: mayHoldEnergy, result: result)
            }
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
        // way, the core types are asked for alone, unless the diver has
        // answered for every one of them already.
        let askCore: () -> Void = { [weak self] in
            guard let self = self else {
                finish(false, nil)
                return
            }
            self.store.requestAuthorization(
                toShare: Self.coreShareTypes, read: nil, completion: finish)
        }
        let afterAll: (Bool, Error?) -> Void = { [weak self] success, error in
            let statuses = Self.coreShareTypes.compactMap {
                self?.store.authorizationStatus(for: $0)
            }
            if Self.asksCoreAlone(error != nil || !success, statuses) {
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

    /// Whether the core types are asked for alone after a request with the
    /// dive series, if Health [refused] it. Workouts may be allowed from
    /// before energy was saved, and energy still be unasked.
    static func asksCoreAlone(_ refused: Bool, _ statuses: [HKAuthorizationStatus]) -> Bool {
        refused && statuses.contains(.notDetermined)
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

    /// [version] as Health hands it back. Health keeps metadata numbers and
    /// sync versions as doubles, so at the size of a dive's version it only
    /// tells versions some hundreds apart. Compare in its terms, or a save it
    /// takes for a repeat looks like a newer one.
    static func storedVersion(_ version: Int64) -> Int64 {
        Int64(exactly: Double(version)) ?? version
    }

    /// The dive's own version, which calorie corrections do not raise.
    private static let diveVersionKey = "SubmersionDiveVersion"

    /// Whether a workout Health already holds, at the requested version or a
    /// later one, may stand for the dive as it is now: it was saved from a
    /// later edit of the dive, or its calories are the ones asked for.
    static func keepsSaved(
        savedDiveVersion: Int64, diveVersion: Int64, energyMatches: Bool
    ) -> Bool {
        savedDiveVersion > diveVersion || energyMatches
    }

    /// Whether deleting a dive's workout has active energy to delete too. A
    /// workout the diver deleted in Health can leave its energy sample
    /// behind, but only if this app ever saved one ([mayHoldEnergy]).
    static func deletionNeedsEnergy(
        hasWorkout: Bool, workoutHasEnergy: Bool, mayHoldEnergy: Bool
    ) -> Bool {
        hasWorkout ? workoutHasEnergy : mayHoldEnergy
    }

    /// What stops a delete, or nil. Workout permission counts only while
    /// Health still holds a workout for the dive: without one there is
    /// nothing of that type to delete, and the dive's record can go.
    static func deletionError(
        hasWorkout: Bool, workouts: Bool, energy: Bool, needsEnergy: Bool
    ) -> String? {
        permissionError(
            workouts: workouts || !hasWorkout, energy: energy, needsEnergy: needsEnergy)
    }

    /// Whether energy left in Health must go before a workout with energy is
    /// saved. With no workout to account for it (the diver deleted that in
    /// Health), it would count beside the new energy, or stand in its place.
    static func clearsEnergyFirst(savesEnergy: Bool, workoutHasEnergy: Bool) -> Bool {
        savesEnergy && !workoutHasEnergy
    }

    /// Whether energy left behind by a replaced workout is deleted after a
    /// save without any. Not when the workout Health kept, saved from a later
    /// edit of the dive, has energy of its own under the same identifier.
    static func clearsLeftoverEnergy(
        savesEnergy: Bool, workoutHasEnergy: Bool, allowed: Bool
    ) -> Bool {
        allowed && !savesEnergy && !workoutHasEnergy
    }

    /// The answer to a save: the workout Health has, which may be one of a
    /// later edit with calories other than those asked for.
    static func savedReply(uuid: String, hasSample: Bool, kcal: NSNumber?) -> [String: Any] {
        var reply: [String: Any] = ["uuid": uuid, "holdsEnergy": hasSample]
        reply["activeKilocalories"] = kcal?.doubleValue
        return reply
    }

    private func savedReply(_ workout: HKWorkout) -> [String: Any] {
        Self.savedReply(
            uuid: workout.uuid.uuidString,
            hasSample: seriesTypes(of: workout).contains(Self.energyType),
            kcal: workout.metadata?[Self.kcalKey] as? NSNumber)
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
              let version = (args["syncVersion"] as? NSNumber)?.int64Value,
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
        let energyOmitted = args["energyOmitted"] as? Bool ?? false
        let syncVersion = Self.storedVersion(version)
        let diveVersion = Self.storedVersion(
            (args["diveVersion"] as? NSNumber)?.int64Value ?? syncVersion)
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
            let newest = existing.max { Self.syncVersion(of: $0) < Self.syncVersion(of: $1) }

            let workout: HKWorkout
            if let held = newest, Self.syncVersion(of: held) >= syncVersion {
                let energyMatches = energyOmitted || Self.matchesEnergy(
                    saved: held.metadata?[Self.kcalKey] as? NSNumber,
                    hasSample: seriesTypes(of: held).contains(Self.energyType),
                    requested: requested)
                guard Self.keepsSaved(savedDiveVersion: Self.diveVersion(of: held),
                                      diveVersion: diveVersion,
                                      energyMatches: energyMatches) else {
                    reply(result, FlutterError(
                        code: "energyVersionConflict", message: nil,
                        details: NSNumber(value: Self.syncVersion(of: held))))
                    return
                }
                if Self.syncVersion(of: held) > syncVersion {
                    reply(result, savedReply(held))
                    return
                }
                // A workout of this version is already there when an earlier
                // save could not delete the workouts it replaced: keep it,
                // and only try those deletes again.
                workout = held
            } else {
                let workoutHasEnergy = existing.contains {
                    seriesTypes(of: $0).contains(Self.energyType)
                }
                // The replaced workout's energy could not be deleted.
                if workoutHasEnergy, !canShare(Self.energyType) {
                    throw Self.seriesNotDeleted
                }
                if Self.clearsEnergyFirst(
                    savesEnergy: requested != nil, workoutHasEnergy: workoutHasEnergy) {
                    try await removeEnergy(diveId)
                }
                workout = try await build(
                    diveId: diveId, syncVersion: syncVersion, diveVersion: diveVersion,
                    start: start, end: end, args: args)
                // Health drops a save it does not take for a newer version,
                // without an error, and hands back the workout it kept.
                if existing.contains(where: { $0.uuid == workout.uuid }) {
                    reply(result, FlutterError(
                        code: "energyVersionConflict", message: nil,
                        details: NSNumber(value: syncVersion)))
                    return
                }
            }

            // Saved: only now do the earlier workouts go. If Health will not
            // delete them yet, the save fails, so the dive keeps its earlier
            // record and the next sweep tries again.
            // Sync replacement can remove the old workout immediately. Keep
            // cleaning its series, but never delete an already-removed UUID.
            try await delete(existing.filter { $0.uuid != workout.uuid }, diveId: diveId)
            if Self.clearsLeftoverEnergy(
                savesEnergy: requested != nil,
                workoutHasEnergy: seriesTypes(of: workout).contains(Self.energyType),
                allowed: canShare(Self.energyType)) {
                try await removeEnergy(diveId)
            }
            reply(result, savedReply(workout))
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
        diveId: String, syncVersion: Int64, diveVersion: Int64,
        start: Date, end: Date, args: [String: Any]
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
                Self.diveVersionKey: NSNumber(value: diveVersion),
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

    /// With [mayHoldEnergy] false, Submersion never saved energy for the
    /// dive, so a workout already gone from Health leaves nothing to delete.
    private func deleteDive(
        _ diveId: String, mayHoldEnergy: Bool, result: @escaping FlutterResult
    ) async {
        guard HKHealthStore.isHealthDataAvailable() else {
            reply(result, false)
            return
        }
        do {
            let existing = try await ownWorkouts(diveId: diveId)
            let needsEnergy = Self.deletionNeedsEnergy(
                hasWorkout: !existing.isEmpty,
                workoutHasEnergy: existing.contains {
                    seriesTypes(of: $0).contains(Self.energyType)
                },
                mayHoldEnergy: mayHoldEnergy)
            if let code = Self.deletionError(hasWorkout: !existing.isEmpty,
                                             workouts: canShare(Self.workoutType),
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

    /// The dive's version [workout] was saved from. A workout saved before
    /// this was kept carries only its sync version, which was the dive's.
    private static func diveVersion(of workout: HKWorkout) -> Int64 {
        (workout.metadata?[diveVersionKey] as? NSNumber)?.int64Value ?? syncVersion(of: workout)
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
