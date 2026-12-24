part of 'backup_service.dart';

/// Writes a new backup into the history in two steps: the stored file first,
/// its copies off the device once they are made.
///
/// An upload can take minutes, and iOS may end a background run at any point
/// of it (issue #6088). The file it stored must be in the history by then, so
/// it can be restored, counts towards retention, and is not made again at the
/// next check.
extension _Recording on BackupService {
  /// Step one: [record], stored on this device and nowhere else yet. With
  /// [awaitsCopies] every copy is noted as missing until [_recordCopies] says
  /// otherwise.
  Future<void> _recordStored(
    BackupRecord record, {
    required BackupSettings settings,
    required bool toChosenFolder,
    required bool awaitsCopies,
  }) async {
    await _preferences.addRecord(record);
    await _preferences.setLastBackupTime(record.timestamp);
    await _saveOutcome(
      record,
      settings: settings,
      toChosenFolder: toChosenFolder,
      needsSignIn: false,
      missedExtras: awaitsCopies ? await _expectedExtraIds() : const [],
    );
    if (!awaitsCopies) return;
    // The backups this one replaces on the device go before the upload, as
    // they go before every other cloud call (issue #4572): a run stopped in
    // its upload never reaches the prune at the end.
    await _oneAtATime(
      () => _pruneLocalCopies(previewOwnRetention(settings.retentionCount)),
    );
  }

  /// Step two: adds to [stored] the copies that were made, and returns the
  /// entry as it now stands. The history is read afresh, because the app and
  /// a background run each keep their own snapshot of it: a change the other
  /// one made during the upload is kept, and an entry it dropped is put back.
  Future<BackupRecord> _recordCopies(
    BackupRecord stored, {
    required BackupSettings settings,
    required bool toChosenFolder,
    required ({String? fileId, String? accountId, bool needsSignIn}) copy,
    required ({List<ExtraCloudCopy> copies, List<String> missed}) extras,
  }) async {
    await _reloadPreferences();
    final current = _preferences
        .getHistory()
        .where((r) => r.id == stored.id)
        .firstOrNull;
    final record = (current ?? stored).copyWith(
      location: copy.fileId == null ? null : BackupLocation.both,
      cloudFileId: copy.fileId,
      cloudAccountId: copy.fileId == null ? null : copy.accountId,
      extraCloudCopies: extras.copies,
    );
    if (current == null) {
      await _preferences.addRecord(record);
    } else {
      await _preferences.updateRecord(record);
    }
    await _saveOutcome(
      record,
      settings: settings,
      toChosenFolder: toChosenFolder,
      needsSignIn: copy.needsSignIn,
      missedExtras: extras.missed,
    );
    return record;
  }

  /// What Settings says about the newest backup, [record].
  Future<void> _saveOutcome(
    BackupRecord record, {
    required BackupSettings settings,
    required bool toChosenFolder,
    required bool needsSignIn,
    required List<String> missedExtras,
  }) async {
    final hasMainCopy = record.cloudFileId != null;
    // Settings > Data health: a cloud copy the diver asked for and did not
    // get. Every backup overwrites it, so one that uploads clears it.
    await _preferences.setLastCloudCopyMissing(
      settings.cloudBackupEnabled && !hasMainCopy,
    );
    await _preferences.setLastCloudCopyNeedsSignIn(needsSignIn);
    await _preferences.setLastExtraCopyMissingIds(missedExtras);
    // An extra copy (issue #3782) puts the backup off the device too, when
    // the main copy did not.
    final offDevice = hasMainCopy || record.extraCloudCopies.isNotEmpty;
    await _preferences.setLastBackupDestination(
      offDevice
          ? LastBackupDestination.cloud
          : toChosenFolder
          ? LastBackupDestination.folder
          : LastBackupDestination.device,
      cloudAccountId: hasMainCopy
          ? record.cloudAccountId
          : record.extraCloudCopies.firstOrNull?.accountId,
    );
  }

  /// The extra accounts the next upload copies to: all but the main copy's
  /// own, which [_copyToExtras] skips.
  Future<List<String>> _expectedExtraIds() async {
    if (_extraCopies.isEmpty) return const [];
    final mainAccountId = _cloudProvider == null
        ? null
        : await _copyAccountIdOrNull();
    return [
      for (final destination in _extraCopies)
        if (destination.accountId != mainAccountId) destination.accountId,
    ];
  }

  /// Picks up what another isolate wrote to the preferences. A scheduled
  /// backup on iOS runs beside the suspended app, whose snapshot of the
  /// history then lacks that run's entry; adding to it would erase the entry.
  /// A failed read keeps the snapshot: it must not cost the diver a backup.
  Future<void> _reloadPreferences() async {
    try {
      await _preferences.reload();
    } catch (e, stack) {
      _log.warning(
        'Could not reread the backup history',
        error: e,
        stackTrace: stack,
      );
    }
  }
}
