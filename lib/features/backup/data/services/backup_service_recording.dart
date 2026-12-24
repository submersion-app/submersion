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
  /// otherwise, and as unfinished, for [_finishCopies] to make if this run is
  /// stopped before it does.
  Future<void> _recordStored(
    BackupRecord record, {
    required BackupSettings settings,
    required bool toChosenFolder,
    required bool chosenFolderUnreachable,
    required bool awaitsCopies,
  }) async {
    await _preferences.addRecord(record);
    // Before the time below, which is what stops the next check from making
    // this backup again.
    await _preferences.setUnfinishedCopiesOf(awaitsCopies ? record.id : null);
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
      () async => _pruneLocalCopies(
        await _prunableNow(
          settings.retentionCount,
          chosenFolderUnreachable: chosenFolderUnreachable,
        ),
      ),
    );
  }

  /// Uploads [stored], whose bytes are at [path], to every place [settings]
  /// ask for, then records what arrived. A failed upload is logged and leaves
  /// its copy missing. Returns the entry as it now stands.
  Future<BackupRecord> _copyOffDevice(
    BackupRecord stored, {
    required String path,
    required BackupSettings settings,
    required bool toChosenFolder,
  }) async {
    ({String? fileId, String? accountId, bool needsSignIn}) copy = (
      fileId: null,
      accountId: null,
      needsSignIn: false,
    );
    ({List<ExtraCloudCopy> copies, List<String> missed}) extras = (
      copies: const [],
      missed: const [],
    );
    final wantsExtras = _wantsExtras(settings);
    await _withSharedUploadSource(
      path,
      stored.filename,
      share: wantsExtras,
      upload: (path, name) async {
        if (_wantsCopy(settings)) copy = await _copyToCloud(path, name);
        if (wantsExtras) extras = await _copyToExtras(path, name);
      },
    );
    return _recordCopies(
      stored,
      settings: settings,
      toChosenFolder: toChosenFolder,
      copy: copy,
      extras: extras,
    );
  }

  /// The cloud copy and a backup folder are independent (#3482): the copy
  /// uploads from a filesystem file holding the stored bytes, never from the
  /// folder's ref, which on Android is a content:// URI.
  bool _wantsCopy(BackupSettings settings) =>
      settings.cloudBackupEnabled && _cloudProvider != null;

  /// Extra copies (issue #3782) ride on the main copy's switch, and run even
  /// when the main copy's own account cannot be reached.
  bool _wantsExtras(BackupSettings settings) =>
      settings.cloudBackupEnabled && _extraCopies.isNotEmpty;

  /// Step two: adds to [stored] the copies that were made, and returns the
  /// entry as it now stands. They are added to the entry as stored now: a
  /// change the app or a background run made to it during the upload is kept,
  /// and an entry the other one dropped is put back.
  Future<BackupRecord> _recordCopies(
    BackupRecord stored, {
    required BackupSettings settings,
    required bool toChosenFolder,
    required ({String? fileId, String? accountId, bool needsSignIn}) copy,
    required ({List<ExtraCloudCopy> copies, List<String> missed}) extras,
  }) async {
    BackupRecord withCopies(BackupRecord entry) => entry.copyWith(
      location: copy.fileId == null ? null : BackupLocation.both,
      cloudFileId: copy.fileId,
      cloudAccountId: copy.fileId == null ? null : copy.accountId,
      extraCloudCopies: extras.copies,
    );
    final changed = await _preferences.changeRecord(stored.id, withCopies);
    final record = changed ?? withCopies(stored);
    if (changed == null) await _preferences.addRecord(record);
    await _saveOutcome(
      record,
      settings: settings,
      toChosenFolder: toChosenFolder,
      needsSignIn: copy.needsSignIn,
      missedExtras: extras.missed,
    );
    // A newer backup may be waiting for its own copies by now.
    if (_preferences.unfinishedCopiesOf == stored.id) {
      await _preferences.setUnfinishedCopiesOf(null);
    }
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

  /// Picks up what another isolate wrote to the preferences: a scheduled
  /// backup on iOS runs beside the suspended app, whose snapshot then lacks
  /// that run's entry. A failed read keeps the snapshot.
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
