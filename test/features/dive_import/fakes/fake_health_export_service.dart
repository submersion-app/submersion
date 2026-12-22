import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

/// An in-memory Apple Health: workouts by dive id.
class FakeHealthExportService implements HealthExportService {
  bool available = true;
  bool authorized = true;

  /// Dive ids whose save throws this code.
  final Map<String, String> failures = {};

  /// Dive ids whose delete throws.
  final Set<String> deleteFailures = {};

  final Map<String, WorkoutPayload> workouts = {};
  final List<String> saveCalls = [];
  final List<String> deleteCalls = [];
  int authorizationRequests = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> requestAuthorization() async {
    authorizationRequests++;
    return authorized;
  }

  @override
  Future<bool> canSave() async => available && authorized;

  @override
  Future<String> saveWorkout(WorkoutPayload payload) async {
    saveCalls.add(payload.diveId);
    final failure = failures[payload.diveId];
    if (failure != null) throw HealthExportException(failure);
    workouts[payload.diveId] = payload;
    return 'workout-${payload.diveId}-${payload.syncVersion}';
  }

  @override
  Future<bool> deleteWorkout(String diveId) async {
    deleteCalls.add(diveId);
    if (deleteFailures.contains(diveId)) {
      throw const HealthExportException('deleteFailed');
    }
    return workouts.remove(diveId) != null;
  }
}
