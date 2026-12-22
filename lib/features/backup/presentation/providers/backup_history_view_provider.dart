import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';

/// How the Backups page's History section shows the backups (issue #5398).
enum BackupHistoryView { list, calendar }

/// The History section's view, remembered per device in BackupPreferences.
/// List until the diver picks otherwise, and for any value it cannot read.
class BackupHistoryViewNotifier extends Notifier<BackupHistoryView> {
  @override
  BackupHistoryView build() {
    final saved = ref.watch(backupPreferencesProvider).historyView;
    return BackupHistoryView.values.asNameMap()[saved] ??
        BackupHistoryView.list;
  }

  Future<void> select(BackupHistoryView view) async {
    state = view;
    await ref.read(backupPreferencesProvider).setHistoryView(view.name);
  }
}

final backupHistoryViewProvider =
    NotifierProvider<BackupHistoryViewNotifier, BackupHistoryView>(
      BackupHistoryViewNotifier.new,
    );
