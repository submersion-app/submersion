import 'package:submersion/core/services/notification_service.dart';

/// Records the kind of every service reminder and the ids cancelled; every
/// other member no-ops.
class RecordingNotificationService implements NotificationService {
  final reminderKinds = <String>[];
  final cancelled = <int>[];

  @override
  Future<void> cancelNotification(int id) async => cancelled.add(id);

  @override
  Future<int> scheduleServiceReminder({
    required String scheduleId,
    required String equipmentId,
    required String equipmentName,
    required String kindName,
    required String? brandModel,
    required DateTime scheduledDate,
    required int daysBefore,
  }) async {
    reminderKinds.add(kindName);
    return 1;
  }

  @override
  Future<Map<String, String?>> pendingDocumentReminders() async => const {};

  @override
  Future<Set<String>> pendingDraftReminderIds() async => const {};

  @override
  Future<Set<String>> pendingFillCardReminders() async => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value();
}
