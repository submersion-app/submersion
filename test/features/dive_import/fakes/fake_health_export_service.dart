import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

/// An in-memory Apple Health: workouts by dive id.
class FakeHealthExportService implements HealthExportService {
  bool available = true;
  bool authorized = true;

  /// Whether the diver allowed active energy beside workouts.
  bool energyAuthorized = true;

  /// What the next permission request sets [energyAuthorized] to, as the
  /// diver answers Health's sheet. Null leaves it.
  bool? energyAnswer;

  /// Dive ids Health holds at this version with other calories.
  final Map<String, int> conflicts = {};

  /// Dive ids whose save throws this code.
  final Map<String, String> failures = {};

  /// Dive ids whose delete throws.
  final Set<String> deleteFailures = {};

  final Map<String, WorkoutPayload> workouts = {};
  final List<String> saveCalls = [];
  final List<String> deleteCalls = [];

  /// Dive id to whether its delete said Health may hold its energy.
  final Map<String, bool> deletedEnergy = {};
  int authorizationRequests = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> requestAuthorization() async {
    authorizationRequests++;
    energyAuthorized = energyAnswer ?? energyAuthorized;
    return authorized;
  }

  @override
  Future<bool> canSave() async => available && authorized;

  @override
  Future<bool> canSaveEnergy() async => available && energyAuthorized;

  @override
  Future<SavedWorkout> saveWorkout(WorkoutPayload payload) async {
    saveCalls.add(payload.diveId);
    final failure = failures[payload.diveId];
    if (failure != null) throw HealthExportException(failure);
    if (payload.activeKilocalories != null && !energyAuthorized) {
      throw const HealthExportException('energyNotAuthorized');
    }
    final held = conflicts[payload.diveId];
    if (held != null && payload.syncVersion <= held) {
      throw HealthExportException('energyVersionConflict', null, held);
    }
    // Health keeps a sync version as a double, so near-equal versions of
    // today's size are one version to it.
    final saved = workouts[payload.diveId];
    if (saved != null &&
        payload.syncVersion.toDouble() <= saved.syncVersion.toDouble()) {
      if (!payload.energyOmitted &&
          saved.diveVersion <= payload.diveVersion &&
          saved.activeKilocalories != payload.activeKilocalories) {
        throw HealthExportException(
          'energyVersionConflict',
          null,
          saved.syncVersion.toDouble().toInt(),
        );
      }
      return _saved(saved);
    }
    workouts[payload.diveId] = payload;
    return _saved(payload);
  }

  static SavedWorkout _saved(WorkoutPayload workout) => SavedWorkout(
    'workout-${workout.diveId}-${workout.syncVersion}',
    holdsEnergy: workout.activeKilocalories != null,
    activeKilocalories: workout.activeKilocalories,
  );

  @override
  Future<bool> deleteWorkout(String diveId, {bool mayHoldEnergy = true}) async {
    deleteCalls.add(diveId);
    deletedEnergy[diveId] = mayHoldEnergy;
    if (deleteFailures.contains(diveId)) {
      throw const HealthExportException('deleteFailed');
    }
    return workouts.remove(diveId) != null;
  }
}
