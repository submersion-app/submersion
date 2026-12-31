import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/logger_service.dart';

import 'package:submersion/features/backup/domain/entities/backup_copy_account.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/backup_settings.dart';

/// Persists backup settings and history to SharedPreferences.
///
/// Backup metadata is stored outside the SQLite database intentionally:
/// restoring an old backup would overwrite the current backup history
/// if it lived in the database being restored.
class BackupPreferences {
  static const String _enabledKey = 'backup_enabled';
  static const String _frequencyKey = 'backup_frequency';
  static const String _retentionCountKey = 'backup_retention_count';
  static const String _crossDeviceRetentionAccountKey =
      'backup_retention_all_devices_account';
  static const String _pinMarkersSyncedKey = 'backup_pin_markers_synced';
  static const String _lastBackupTimeKey = 'backup_last_time';
  static const String _cloudBackupEnabledKey = 'backup_cloud_enabled';
  static const String _backupLocationKey = 'backup_location';
  static const String _backupLocationBookmarkKey = 'backup_location_bookmark';
  static const String _backupLocationLabelKey = 'backup_location_label';
  static const String _historyKey = 'backup_history';
  static const String _backupEncryptionEnabledKey = 'backup_encryption_enabled';
  static const String _lastScheduledFailureAtKey =
      'backup_last_scheduled_failure_at';
  static const String _lastScheduledFailureMessageKey =
      'backup_last_scheduled_failure_message';
  static const String _lastCloudCopyMissingKey =
      'backup_last_cloud_copy_missing';
  static const String _lastCloudCopyNeedsSignInKey =
      'backup_last_cloud_copy_needs_sign_in';
  static const String _lastBackupDestinationKey = 'backup_last_destination';
  static const String _lastBackupCloudAccountIdKey =
      'backup_last_cloud_account_id';
  static const String _copyAccountIdKey = 'backup_copy_account_id';
  static const String _copyAccountKindKey = 'backup_copy_account_kind';
  static const String _extraCopyAccountsKey = 'backup_extra_copy_accounts';
  static const String _lastExtraCopyMissingKey =
      'backup_last_extra_copy_missing';
  static const String _historyViewKey = 'backup_history_view';
  static const String _unfinishedCopiesOfKey = 'backup_unfinished_copies_of';

  /// The end of the last queued [_inTurn] action on each store in this
  /// isolate, while one runs.
  static final _turns = Expando<Future<void>>('backup history');

  static const _log = LoggerService('BackupPreferences');

  final SharedPreferences _prefs;

  BackupPreferences(this._prefs);

  /// The store the history is kept in. Every [BackupPreferences] over the
  /// same store shares it, so it identifies the history for a lock.
  Object get store => _prefs;

  // ===========================================================================
  // Settings
  // ===========================================================================

  /// The stored "Keep" count. Any count above the typed maximum is shown as
  /// Keep all, so it reads as the Keep all sentinel too: every pruning path
  /// then keeps everything, rather than treating, say, 10000 as a limit
  /// (issue #4535).
  int _readRetentionCount() {
    final count = _prefs.getInt(_retentionCountKey) ?? 10;
    return BackupSettings.countKeepsAll(count)
        ? BackupSettings.keepAllRetentionCount
        : count;
  }

  BackupSettings getSettings() {
    final lastBackupMs = _prefs.getInt(_lastBackupTimeKey);
    final failedMs = _prefs.getInt(_lastScheduledFailureAtKey);
    // An id without a kind this build knows is no destination: the copy
    // then goes where sync goes, as it did before destinations existed.
    final copyKind = AccountKind.values
        .asNameMap()[_prefs.getString(_copyAccountKindKey)];
    final copyId = copyKind == null
        ? null
        : _prefs.getString(_copyAccountIdKey);
    return BackupSettings(
      enabled: _prefs.getBool(_enabledKey) ?? false,
      frequency: _parseFrequency(_prefs.getString(_frequencyKey)),
      retentionCount: _readRetentionCount(),
      lastBackupTime: lastBackupMs != null
          ? DateTime.fromMillisecondsSinceEpoch(lastBackupMs)
          : null,
      cloudBackupEnabled: _prefs.getBool(_cloudBackupEnabledKey) ?? false,
      backupLocation: _prefs.getString(_backupLocationKey),
      backupEncryptionEnabled:
          _prefs.getBool(_backupEncryptionEnabledKey) ?? false,
      lastScheduledFailureAt: failedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(failedMs)
          : null,
      lastScheduledFailureMessage: _prefs.getString(
        _lastScheduledFailureMessageKey,
      ),
      lastCloudCopyMissing: _prefs.getBool(_lastCloudCopyMissingKey) ?? false,
      lastCloudCopyNeedsSignIn:
          _prefs.getBool(_lastCloudCopyNeedsSignInKey) ?? false,
      lastBackupDestination: LastBackupDestination.values
          .asNameMap()[_prefs.getString(_lastBackupDestinationKey)],
      lastBackupCloudAccountId: _prefs.getString(_lastBackupCloudAccountIdKey),
      copyAccountId: copyId,
      copyAccountKind: copyId == null ? null : copyKind,
      crossDeviceRetentionAccount: _prefs.getString(
        _crossDeviceRetentionAccountKey,
      ),
      extraCopyAccounts: _readExtraCopyAccounts(),
      lastExtraCopyMissingIds:
          _prefs.getStringList(_lastExtraCopyMissingKey) ?? const [],
    );
  }

  /// The extra copy accounts (issue #3782). Unreadable JSON is none, and an
  /// entry this build cannot use is skipped.
  List<BackupCopyAccount> _readExtraCopyAccounts() {
    final raw = _prefs.getString(_extraCopyAccountsKey);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [for (final entry in decoded) ?BackupCopyAccount.fromJson(entry)];
    } on FormatException {
      return const [];
    }
  }

  /// The accounts each backup is also copied to, in order (issue #3782).
  Future<void> setExtraCopyAccounts(List<BackupCopyAccount> accounts) async {
    if (accounts.isEmpty) {
      await _prefs.remove(_extraCopyAccountsKey);
      return;
    }
    await _prefs.setString(
      _extraCopyAccountsKey,
      jsonEncode([for (final a in accounts) a.toJson()]),
    );
  }

  /// The extra accounts the most recent backup did not reach.
  Future<void> setLastExtraCopyMissingIds(List<String> accountIds) async {
    if (accountIds.isEmpty) {
      await _prefs.remove(_lastExtraCopyMissingKey);
      return;
    }
    await _prefs.setStringList(_lastExtraCopyMissingKey, accountIds);
  }

  Future<void> setEnabled(bool value) async {
    await _prefs.setBool(_enabledKey, value);
  }

  Future<void> setBackupEncryptionEnabled(bool value) async {
    await _prefs.setBool(_backupEncryptionEnabledKey, value);
  }

  Future<void> setFrequency(BackupFrequency frequency) async {
    await _prefs.setString(_frequencyKey, frequency.name);
  }

  Future<void> setRetentionCount(int count) async {
    await _prefs.setInt(_retentionCountKey, count);
  }

  /// Turns the cross-device retention switch on for the cloud folder
  /// [accountKey] names, or off when null (issue #3503).
  Future<void> setCrossDeviceRetentionAccount(String? accountKey) async {
    if (accountKey == null) {
      await _prefs.remove(_crossDeviceRetentionAccountKey);
    } else {
      await _prefs.setString(_crossDeviceRetentionAccountKey, accountKey);
    }
  }

  /// What the last successful pin-marker reconcile mirrored (issue #3503):
  /// the folder key and the pinned stems. A prune lists the cloud folder to
  /// reconcile only when this no longer matches the pins.
  String? getPinMarkersSynced() => _prefs.getString(_pinMarkersSyncedKey);

  Future<void> setPinMarkersSynced(String state) async {
    await _prefs.setString(_pinMarkersSyncedKey, state);
  }

  /// How the History section shows the backups (issue #5398), by name;
  /// null when never chosen. Kept here rather than in the database so a
  /// restore or a sync never changes this device's choice.
  String? get historyView => _prefs.getString(_historyViewKey);

  Future<void> setHistoryView(String name) async {
    await _prefs.setString(_historyViewKey, name);
  }

  Future<void> setLastBackupTime(DateTime time) async {
    await _prefs.setInt(_lastBackupTimeKey, time.millisecondsSinceEpoch);
  }

  /// Re-reads values another isolate (the WorkManager backup job) wrote.
  Future<void> reload() => _inTurn(_prefs.reload);

  /// Records a failed scheduled backup (Settings > Data health, #3394).
  Future<void> setLastScheduledFailure(DateTime at, String message) async {
    await _prefs.setInt(_lastScheduledFailureAtKey, at.millisecondsSinceEpoch);
    await _prefs.setString(_lastScheduledFailureMessageKey, message);
  }

  /// Whether the most recent backup's requested cloud copy is missing.
  Future<void> setLastCloudCopyMissing(bool value) async {
    await _prefs.setBool(_lastCloudCopyMissingKey, value);
  }

  /// Whether that copy is missing because the server refused the account.
  Future<void> setLastCloudCopyNeedsSignIn(bool value) async {
    await _prefs.setBool(_lastCloudCopyNeedsSignInKey, value);
  }

  /// Where the most recent backup went (Settings > Data, #3482), and for a
  /// cloud copy the sync account it went to. Any other destination drops the
  /// account, so an old cloud account is never named for a local backup.
  Future<void> setLastBackupDestination(
    LastBackupDestination value, {
    String? cloudAccountId,
  }) async {
    await _prefs.setString(_lastBackupDestinationKey, value.name);
    if (value == LastBackupDestination.cloud && cloudAccountId != null) {
      await _prefs.setString(_lastBackupCloudAccountIdKey, cloudAccountId);
    } else {
      await _prefs.remove(_lastBackupCloudAccountIdKey);
    }
  }

  /// The roster row the cloud copy goes to (Settings > Data, #3482); null
  /// for both means the same account as sync. The kind is written first and
  /// removed last, so a crash between the writes never leaves an id that
  /// reads without its kind.
  Future<void> setCopyDestination({
    required String? accountId,
    required AccountKind? kind,
  }) async {
    if (accountId == null || kind == null) {
      await _prefs.remove(_copyAccountIdKey);
      await _prefs.remove(_copyAccountKindKey);
      return;
    }
    await _prefs.setString(_copyAccountKindKey, kind.name);
    await _prefs.setString(_copyAccountIdKey, accountId);
  }

  Future<void> setCloudBackupEnabled(bool value) async {
    await _prefs.setBool(_cloudBackupEnabledKey, value);
  }

  Future<void> setBackupLocation(String? path) async {
    if (path == null) {
      await _prefs.remove(_backupLocationKey);
      // The bookmark only has meaning paired with a location, so clearing the
      // location (reset to default) must drop the bookmark too -- otherwise a
      // dangling security-scoped bookmark would linger.
      await _prefs.remove(_backupLocationBookmarkKey);
      // The label is likewise meaningless without a location.
      await _prefs.remove(_backupLocationLabelKey);
    } else {
      await _prefs.setString(_backupLocationKey, path);
    }
  }

  /// Persists the security-scoped bookmark bytes for the custom backup
  /// location (Apple platforms), stored as base64. Null removes it.
  Future<void> setBackupLocationBookmark(List<int>? bytes) async {
    if (bytes == null) {
      await _prefs.remove(_backupLocationBookmarkKey);
    } else {
      await _prefs.setString(_backupLocationBookmarkKey, base64Encode(bytes));
    }
  }

  /// Reads the stored backup-location bookmark bytes, or null if none is set.
  Uint8List? getBackupLocationBookmark() {
    final encoded = _prefs.getString(_backupLocationBookmarkKey);
    if (encoded == null) return null;
    return base64Decode(encoded);
  }

  /// Human label for the custom backup location (e.g. the SAF folder's display
  /// name on Android), shown in settings instead of a raw `content://` URI.
  Future<void> setBackupLocationLabel(String? label) async {
    if (label == null) {
      await _prefs.remove(_backupLocationLabelKey);
    } else {
      await _prefs.setString(_backupLocationLabelKey, label);
    }
  }

  String? get backupLocationLabel => _prefs.getString(_backupLocationLabelKey);

  /// The backup whose copies off the device are still to be made (issue
  /// #6088). Set once it is stored and cleared once its uploads have ended,
  /// so it outlives a run the system stopped in between.
  String? get unfinishedCopiesOf => _prefs.getString(_unfinishedCopiesOfKey);

  Future<void> setUnfinishedCopiesOf(String? recordId) async {
    if (recordId == null) {
      await _prefs.remove(_unfinishedCopiesOfKey);
    } else {
      await _prefs.setString(_unfinishedCopiesOfKey, recordId);
    }
  }

  // ===========================================================================
  // History
  //
  // The app and a background run each hold their own snapshot of the store,
  // and on iOS they run side by side (issue #6088). Every change is therefore
  // made to the history as stored now, never to a list or a record read
  // earlier, which would undo what the other one wrote since.
  // ===========================================================================

  List<BackupRecord> getHistory() {
    final json = _prefs.getString(_historyKey);
    if (json == null || json.isEmpty) return [];

    final list = jsonDecode(json) as List<dynamic>;
    return list
        .map((e) => BackupRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> addRecord(BackupRecord record) =>
      changeHistory((stored) => [record, ...stored]);

  Future<void> removeRecord(String recordId) => changeHistory(
    (stored) => [
      for (final r in stored)
        if (r.id != recordId) r,
    ],
  );

  /// Applies [change] to the stored record [recordId] and returns the result,
  /// or null when the history no longer has it.
  Future<BackupRecord?> changeRecord(
    String recordId,
    BackupRecord Function(BackupRecord stored) change,
  ) async {
    BackupRecord? changed;
    await changeHistory(
      (stored) => [
        for (final r in stored)
          if (r.id == recordId) changed = change(r) else r,
      ],
    );
    return changed;
  }

  /// Replaces the history with what [change] makes of the stored one. Changes
  /// run one at a time, so two started together both land.
  Future<void> changeHistory(
    List<BackupRecord> Function(List<BackupRecord> stored) change,
  ) => _inTurn(() async {
    try {
      await _prefs.reload();
    } catch (e, stack) {
      // The snapshot will do: a failed read must not cost the diver the
      // record of a backup.
      _log.warning(
        'Could not reread the backup history',
        error: e,
        stackTrace: stack,
      );
    }
    await _saveHistory(change(getHistory()));
  });

  /// Runs [action] once every one started before it on this store has ended.
  /// A reload in between would refill the cache with values read before the
  /// last write.
  Future<T> _inTurn<T>(Future<T> Function() action) async {
    final before = _turns[_prefs];
    final done = Completer<void>();
    _turns[_prefs] = done.future;
    try {
      await before;
      return await action();
    } finally {
      if (identical(_turns[_prefs], done.future)) _turns[_prefs] = null;
      done.complete();
    }
  }

  @visibleForTesting
  Future<void> setHistory(List<BackupRecord> records) => _saveHistory(records);

  Future<void> _saveHistory(List<BackupRecord> records) async {
    final json = jsonEncode(records.map((r) => r.toJson()).toList());
    await _prefs.setString(_historyKey, json);
  }

  // ===========================================================================
  // Helpers
  // ===========================================================================

  BackupFrequency _parseFrequency(String? value) {
    if (value == null) return BackupFrequency.weekly;
    return BackupFrequency.values.asNameMap()[value] ?? BackupFrequency.weekly;
  }
}
