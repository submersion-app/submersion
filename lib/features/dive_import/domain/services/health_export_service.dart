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

  /// Saves [payload] and returns the saved workout's identifier. A workout
  /// this app saved earlier for the same dive is replaced. Throws
  /// [HealthExportException] when the store refuses it.
  Future<String> saveWorkout(WorkoutPayload payload);

  /// Deletes the workout this app saved for [diveId], with its series. True
  /// when there was one. Workouts other apps saved are never touched.
  ///
  /// [mayHoldEnergy] is false for a dive never saved with active energy. A
  /// workout the diver deleted in Health can leave its energy behind, so
  /// otherwise the delete is refused until Submersion may delete energy.
  Future<bool> deleteWorkout(String diveId, {bool mayHoldEnergy = true});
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
