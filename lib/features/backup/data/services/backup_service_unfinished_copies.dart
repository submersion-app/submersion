part of 'backup_service.dart';

/// Makes the copies a stopped run left out (issue #6088). iOS and Android may
/// end a background run while it uploads, and a desktop app may be closed
/// then. The backup is stored and counts as made, so no schedule would make
/// it, or its copies, again before the next one is due.
extension _UnfinishedCopies on BackupService {
  /// How long a backup's own run is left to finish its uploads. Longer than
  /// Android lets a background run last, so the two do not upload at once.
  static const _ownRunTime = Duration(minutes: 30);

  /// See [BackupService.finishCopies].
  Future<BackupRecord?> _finishCopies() async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.backup);
    await _reloadPreferences();
    final id = _preferences.unfinishedCopiesOf;
    if (id == null) return null;
    final settings = _preferences.getSettings();
    final stored = _preferences
        .getHistory()
        .where((r) => r.id == id)
        .firstOrNull;
    if (stored == null || !settings.cloudBackupEnabled) {
      // Deleted since, or no longer asked for.
      await _preferences.setUnfinishedCopiesOf(null);
      return null;
    }
    // The absolute value, so a clock set back does not hold it for good.
    final age = DateTime.now().difference(stored.timestamp).abs();
    if (age < _ownRunTime) {
      _log.info('Unfinished backup copies wait: their own run may still go on');
      return null;
    }
    if (!await _reachesAnyCloudAccount()) {
      _log.info('Unfinished backup copies wait: no cloud account in reach');
      return null;
    }
    _log.info('Finishing the copies of "${stored.filename}"');
    // Only reads the backup, so a folder out of reach is no reason to reset
    // it, whoever runs this.
    final lease = await BackupService.resolveBackupTargetLeased(
      _preferences,
      saf: _safPort,
      keepUnresolvedBookmark: true,
    );
    try {
      final PreparedBackupFile source;
      try {
        source = await _resolveBackupSource(stored);
      } catch (e, stack) {
        _log.warning(
          'Unfinished backup copies wait: the backup is out of reach',
          error: e,
          stackTrace: stack,
        );
        return null;
      }
      final BackupRecord finished;
      try {
        finished = await _copyOffDevice(
          stored,
          path: source.path,
          settings: settings,
          // Noted when the backup was stored.
          toChosenFolder:
              settings.lastBackupDestination == LastBackupDestination.folder,
        );
      } finally {
        await source.discard();
      }
      // The stopped run never got this far.
      await pruneOldBackups(
        settings.retentionCount,
        chosenFolderUnreachable: _keepsUnreachableFolder(lease),
      );
      return finished;
    } finally {
      await lease.release();
    }
  }

  /// Whether [lease] is the default folder standing in for a chosen one that
  /// stays chosen. Its backups are then out of reach, not gone.
  bool _keepsUnreachableFolder(BackupTargetLease lease) =>
      lease.fellBack && _preferences.getSettings().backupLocation != null;
}
