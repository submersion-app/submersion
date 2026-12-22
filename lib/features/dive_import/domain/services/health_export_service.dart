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

  /// Saves [payload] and returns the saved workout's identifier. A workout
  /// this app saved earlier for the same dive is replaced. Throws
  /// [HealthExportException] when the store refuses it.
  Future<String> saveWorkout(WorkoutPayload payload);

  /// Deletes the workout this app saved for [diveId], with its series. True
  /// when there was one. Workouts other apps saved are never touched.
  Future<bool> deleteWorkout(String diveId);
}

/// A save or delete the health store refused.
class HealthExportException implements Exception {
  const HealthExportException(this.code, [this.message]);

  /// `notAuthorized`, `unavailable`, `invalidArguments` or `saveFailed`.
  final String code;
  final String? message;

  @override
  String toString() =>
      'HealthExportException($code${message == null ? '' : ': $message'})';
}
