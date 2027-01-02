import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';

/// Saves dives to a health store as workouts (issue #2931). Apple Health on
/// iOS is the only one.
abstract class HealthExportService {
  /// Whether this device has a health store to save to at all.
  Future<bool> isAvailable();

  /// Asks for permission to save workouts and their series, prompting only
  /// the first time. True when workouts may be saved.
  Future<bool> requestAuthorization();

  /// Whether workouts may be saved now, without asking. For background
  /// saves, which must never put a permission sheet in front of the diver.
  Future<bool> canSave();

  /// Whether active energy may be saved now, without asking. The diver can
  /// allow workouts and refuse this.
  Future<bool> canSaveEnergy();

  /// Saves [payload] and returns the workout the store now has for the dive.
  /// A workout this app saved earlier for the same dive is replaced, unless
  /// it was saved from a later edit of the dive: that one is kept, with its
  /// own calories. Throws [HealthExportException] when the store refuses it.
  Future<SavedWorkout> saveWorkout(WorkoutPayload payload);

  /// Deletes the workout this app saved for [diveId], with its series. True
  /// when there was one. Workouts other apps saved are never touched.
  ///
  /// [mayHoldEnergy] is false for a dive never saved with active energy. A
  /// workout the diver deleted in Health can leave its energy behind, so
  /// otherwise the delete is refused until Submersion may delete energy.
  Future<bool> deleteWorkout(String diveId, {bool mayHoldEnergy = true});
}

/// The workout the health store has for a dive after a save.
class SavedWorkout extends Equatable {
  const SavedWorkout(
    this.uuid, {
    this.holdsEnergy = false,
    this.activeKilocalories,
  });

  final String uuid;

  /// Whether the workout carries active energy.
  final bool holdsEnergy;

  /// The active energy the workout carries, if any and known.
  final double? activeKilocalories;

  /// Whether the workout's energy is [kcal], or none when that is null.
  bool hasEnergy(double? kcal) =>
      holdsEnergy == (kcal != null) && activeKilocalories == kcal;

  @override
  List<Object?> get props => [uuid, holdsEnergy, activeKilocalories];
}

/// A save or delete the health store refused.
class HealthExportException implements Exception {
  const HealthExportException(this.code, [this.message, this.heldVersion]);

  /// `notAuthorized`, `unavailable`, `invalidArguments`, `saveFailed`,
  /// `seriesDenied`, `energyNotAuthorized` or `energyVersionConflict`.
  final String code;
  final String? message;

  /// For `energyVersionConflict`, the version of the workout Health holds
  /// with other calories.
  final int? heldVersion;

  @override
  String toString() =>
      'HealthExportException($code${message == null ? '' : ': $message'})';
}
