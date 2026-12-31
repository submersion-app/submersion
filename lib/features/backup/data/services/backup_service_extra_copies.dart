part of 'backup_service.dart';

/// The pins of the accounts one prune reaches outside the main folder
/// (issue #5675), each account listed once however many records it holds.
/// [known] holds pins read already, the main folder's when the prune
/// listed it, so that folder is not listed again.
class _AccountPins {
  _AccountPins(
    this._read, {
    Map<CloudStorageProvider, Set<String>> known = const {},
  }) {
    for (final MapEntry(:key, :value) in known.entries) {
      _pins[key] = Future.value(value);
    }
  }

  final Future<Set<String>?> Function(CloudStorageProvider account) _read;
  final _pins = Map<CloudStorageProvider, Future<Set<String>?>>.identity();

  /// The stems another device has pinned in [account]; null when its
  /// folder cannot be listed.
  Future<Set<String>?> of(CloudStorageProvider account) =>
      _pins.putIfAbsent(account, () => _read(account));
}

/// The extra accounts a backup is also copied to (issue #3782), beside the
/// main copy in [_CloudCopy]. Each account is handled on its own: a failure
/// in one is logged and never reaches the backup, the main copy or the other
/// accounts.
extension _ExtraCopies on BackupService {
  /// Uploads [sourcePath] as [storedName] to every extra account, in order.
  /// Never throws. An account the main copy also goes to is skipped, so one
  /// account never receives the same backup twice; it is not missed either.
  /// With no main provider here nothing goes there, so that account is then
  /// copied to as an extra. [missed] holds the accounts that got no copy.
  Future<({List<ExtraCloudCopy> copies, List<String> missed})> _copyToExtras(
    String sourcePath,
    String storedName,
  ) async {
    if (_extraCopies.isEmpty) {
      return (copies: const <ExtraCloudCopy>[], missed: const <String>[]);
    }
    final mainAccountId = _cloudProvider == null
        ? null
        : await _copyAccountIdOrNull();
    final copies = <ExtraCloudCopy>[];
    final missed = <String>[];
    for (final destination in _extraCopies) {
      final accountId = destination.accountId;
      if (accountId == mainAccountId) continue;
      // A destination built while its row was still being looked up comes
      // with no provider: the roster confirms the row now (issue #5675), so
      // the copy is not missed, and a row it no longer has still gets none.
      final provider =
          destination.provider ?? await _copyProviderFor(accountId);
      if (provider == null) {
        _log.warning('Extra backup copy skipped, account unreachable');
        missed.add(accountId);
        continue;
      }
      try {
        final fileId = await _uploadToCloud(
          sourcePath,
          storedName,
          via: provider,
        );
        if (fileId == null) {
          missed.add(accountId);
        } else {
          copies.add(ExtraCloudCopy(accountId: accountId, fileId: fileId));
        }
      } catch (e, stack) {
        _log.error(
          'Extra backup copy failed, other copies unaffected',
          error: e,
          stackTrace: stack,
        );
        missed.add(accountId);
      }
    }
    return (copies: copies, missed: missed);
  }

  /// Runs [upload] with the bytes every copy of one backup sends. With
  /// [share] (more than one account gets a copy), sync encryption on and
  /// this device unlocked, that is one framed .sbe made for all of them,
  /// which each upload then sends verbatim: the backup is encrypted once,
  /// not once per account. Otherwise, or when the framing fails, it is
  /// [path] as [name], and each upload frames (or fails closed) on its own.
  Future<void> _withSharedUploadSource(
    String path,
    String name, {
    required bool share,
    required Future<void> Function(String path, String name) upload,
  }) async {
    final framed = share ? await _frameOnce(path, name) : null;
    if (framed == null) return upload(path, name);
    try {
      await upload(framed.path, framed.name);
    } finally {
      await _deleteTempQuietly(framed.path);
    }
  }

  /// [path] framed with the sync key as `<name>.sbe` in temp, as
  /// [_uploadToCloud] frames a copy; null when no framing is needed or it
  /// cannot be done here.
  Future<({String path, String name})?> _frameOnce(
    String path,
    String name,
  ) async {
    if (!(_syncPreferences?.syncEncryptionEnabled ?? false)) return null;
    String? framedPath;
    try {
      if (await BackupCrypto.isEncryptedBackup(path)) return null;
      final unlocked = await _unlockedSyncKey();
      if (unlocked == null) return null;
      final framedName =
          p.basenameWithoutExtension(name) + BackupCrypto.fileExtension;
      final tempDir = await resolveSyncTempDir();
      framedPath = p.join(tempDir.path, '${_uuid.v4()}-$framedName');
      await BackupCrypto.encryptFile(
        inPath: path,
        outPath: framedPath,
        mlk: unlocked.mlk,
        libraryKeyId: unlocked.libraryKeyId,
        keyslotBytes: unlocked.keyslotBytes,
      );
      return (path: framedPath, name: framedName);
    } catch (e, stack) {
      _log.warning(
        'Could not frame the backup once for every copy',
        error: e,
        stackTrace: stack,
      );
      if (framedPath != null) await _deleteTempQuietly(framedPath);
      return null;
    }
  }

  /// The provider for [accountId] while it is an extra destination this
  /// device can reach; null otherwise.
  CloudStorageProvider? _extraProviderFor(String accountId) {
    for (final destination in _extraCopies) {
      if (destination.accountId == accountId) return destination.provider;
    }
    return null;
  }

  /// The provider that reaches a copy kept in [accountId]: its extra
  /// destination, else the main copy's when the main copy now goes to that
  /// account (chosen as the main copy since, which takes it off the extras,
  /// or the sync account it follows), else the roster's row for it (issue
  /// #5675); null when none reaches it or the roster cannot be read.
  Future<CloudStorageProvider?> _copyProviderFor(String accountId) async {
    try {
      return await _copyProviderOrThrow(accountId);
    } catch (e, stack) {
      _log.warning(
        'Could not look up the account of a backup copy',
        error: e,
        stackTrace: stack,
      );
      return null;
    }
  }

  /// [_copyProviderFor], throwing when the roster cannot be read, so a
  /// caller can tell a failed lookup from a row confirmed gone.
  Future<CloudStorageProvider?> _copyProviderOrThrow(String accountId) async {
    final extra = _extraProviderFor(accountId);
    if (extra != null) return extra;
    final main = _cloudProvider;
    if (main != null && accountId == await _copyAccountIdOrNull()) {
      return main;
    }
    return _rosterProviderFor(accountId);
  }

  /// The provider for the roster row [accountId] when no extra destination
  /// reaches it: an account taken off the extras, whose copies stay until
  /// their backups are removed, or one whose row was still being looked up
  /// when this service was built. Null when the row is gone or has no
  /// adapter; throws when the roster cannot be read.
  ///
  /// The roster is asked every time, since this service can outlive a row
  /// removed meanwhile; only the provider it gives is reused, while the row
  /// stays, so one account is still one provider.
  Future<CloudStorageProvider?> _rosterProviderFor(String accountId) async {
    final resolve = _copyAccountResolver;
    if (resolve == null) return null;
    final provider = await resolve(accountId);
    if (provider == null) {
      _resolvedCopyAccounts.remove(accountId);
      return null;
    }
    return _resolvedCopyAccounts.putIfAbsent(accountId, () => provider);
  }

  /// Every account the history's copies went to that this device can still
  /// reach, extra copies and main copies the main provider misses alike,
  /// beside the extra destinations, one provider each. An unreadable
  /// history leaves the extra destinations alone, so the caller still
  /// clears them and the main copy.
  Future<Iterable<CloudStorageProvider>> _accountsHoldingCopies() async {
    final accounts = Set<CloudStorageProvider>.identity()
      ..addAll(_reachableExtraProviders);
    final List<BackupRecord> history;
    try {
      history = _preferences.getHistory();
    } catch (e, stack) {
      _log.warning(
        'Could not read the backup history for the accounts of its copies',
        error: e,
        stackTrace: stack,
      );
      return accounts;
    }
    final ids = {
      for (final record in history) ...[
        ?record.cloudAccountId,
        for (final copy in record.extraCloudCopies) copy.accountId,
      ],
    };
    for (final id in ids) {
      final provider = await _copyProviderFor(id);
      if (provider != null) accounts.add(provider);
    }
    return accounts;
  }

  /// Whether any of [record]'s extra copies can be reached from here.
  Future<bool> _extraCopyReachable(BackupRecord record) async {
    for (final copy in record.extraCloudCopies) {
      if (await _copyProviderFor(copy.accountId) != null) return true;
    }
    return false;
  }

  /// Deletes [record]'s extra copies from every account still reachable,
  /// pushing each account's deletes once on a backend that defers them.
  /// Never throws. A copy that cannot be reached, or whose account refuses
  /// the delete, is left where it is and forgotten with its record: keeping
  /// the record would keep a local file the diver asked to remove.
  ///
  /// With [deferFlushTo], the accounts deleted from are added to it and left
  /// for the caller to push with [_flushExtraDeletes], once for many records.
  /// A copy another device has pinned in [pins] stays where it is too.
  Future<void> _deleteExtraCopies(
    BackupRecord record, {
    Set<CloudStorageProvider>? deferFlushTo,
    _AccountPins? pins,
  }) async {
    final touched = deferFlushTo ?? Set<CloudStorageProvider>.identity();
    for (final copy in record.extraCloudCopies) {
      await _deleteCopyIn(
        copy.accountId,
        copy.fileId,
        record: record,
        what: 'Extra backup copy',
        touched: touched,
        pins: pins,
      );
    }
    if (deferFlushTo == null) await _flushExtraDeletes(touched);
  }

  /// Deletes [record]'s main cloud copy when the main provider does not
  /// reach it ([_mainCopyElsewhereAccount]), reaching its account through
  /// the roster as for an extra copy (issue #5675). Never throws; the copy
  /// is forgotten with its record either way, and [deferFlushTo] and [pins]
  /// work as for [_deleteExtraCopies].
  ///
  /// Only a record that noted its account is touched, and only while the
  /// account the copy goes to now is known: a copy from before accounts
  /// were noted, or one this device cannot place, is left to the old rules,
  /// since a file id names nothing, or something else, in another account.
  Future<void> _deleteMainCopyElsewhere(
    BackupRecord record, {
    Set<CloudStorageProvider>? deferFlushTo,
    _AccountPins? pins,
  }) async {
    final accountId = await _mainCopyElsewhereAccount(record);
    if (accountId == null) return;
    final moved = accountId != await _copyAccountIdOrNull();
    final touched = deferFlushTo ?? Set<CloudStorageProvider>.identity();
    await _deleteCopyIn(
      accountId,
      record.cloudFileId!,
      record: record,
      what: moved ? 'Old main backup copy' : 'Main backup copy',
      touched: touched,
      pins: pins,
    );
    if (deferFlushTo == null) await _flushExtraDeletes(touched);
  }

  /// The account [record]'s main copy is in when the main provider does not
  /// reach it there (issue #5675): an account the copy no longer goes to
  /// (the diver moved it), or the one it goes to now while no main provider
  /// is here (that row's roster check still running, or sync signed out).
  /// Null for a copy the main provider reaches, a record that noted no
  /// account, or while the current account cannot be read.
  Future<String?> _mainCopyElsewhereAccount(BackupRecord record) async {
    final accountId = record.cloudAccountId;
    if (record.cloudFileId == null || accountId == null) return null;
    final now = await _copyAccountIdOrNull();
    if (now == null) return null;
    return accountId == now && _cloudProvider != null ? null : accountId;
  }

  /// The provider for [record]'s main copy the main provider does not reach,
  /// through the roster ([_mainCopyElsewhereAccount]); null when there is
  /// none or it cannot be reached.
  Future<CloudStorageProvider?> _mainCopyElsewhereProvider(
    BackupRecord record,
  ) async {
    final accountId = await _mainCopyElsewhereAccount(record);
    return accountId == null ? null : _copyProviderFor(accountId);
  }

  /// [record]'s main copy the main provider does not reach, fetched through
  /// the roster; null when no provider reaches it. A failed download throws:
  /// the account is connected, so that failure, not the account, is what
  /// went wrong.
  Future<PreparedBackupFile?> _fetchMainCopyElsewhere(
    BackupRecord record,
  ) async {
    final provider = await _mainCopyElsewhereProvider(record);
    if (provider == null) return null;
    final fetched = await _fetchToTemp(
      record,
      (dest) => provider.downloadToFile(record.cloudFileId!, dest),
    );
    _log.info('Fetched the backup from its main copy through the roster');
    return fetched;
  }

  /// The [_AccountPins] for one prune: the stems devices other than
  /// [deviceId] have pinned in each account, since an account outside the
  /// main folder can be another device's own backup folder (the old sync
  /// folder, most often) and its pins keep their copies as the main
  /// folder's keep theirs. [known] holds pins read already.
  _AccountPins _accountPins(
    String? deviceId, {
    Map<CloudStorageProvider, Set<String>> known = const {},
  }) => _AccountPins(known: known, (account) async {
    try {
      final listing = await _readCloudFolder(
        account,
      ).timeout(_cloudListingTimeout);
      if (listing == null) return null;
      return _stemsPinnedElsewhere(listing, deviceId: deviceId);
    } catch (e, stack) {
      _log.warning(
        'Pins of another account holding backup copies unreadable',
        error: e,
        stackTrace: stack,
      );
      return null;
    }
  });

  /// Whether pruning must keep [record] for the next prune: one of its
  /// copies outside the main folder is in an account that cannot be looked
  /// up, or whose pins cannot be read. Deleting it then could delete a copy
  /// another device pinned, and forgetting it would leave the copy with no
  /// record (issue #5675). An account gone from the roster holds nothing:
  /// its copy can never be reached from here.
  Future<bool> _heldForPins(BackupRecord record, _AccountPins pins) async {
    final accounts = [
      ?await _mainCopyElsewhereAccount(record),
      for (final copy in record.extraCloudCopies) copy.accountId,
    ];
    for (final accountId in accounts) {
      final CloudStorageProvider? provider;
      try {
        provider = await _copyProviderOrThrow(accountId);
      } catch (e, stack) {
        _log.warning(
          'Pruned backup kept for the next prune, the account of a copy '
          'could not be looked up: "${record.filename}"',
          error: e,
          stackTrace: stack,
        );
        return true;
      }
      if (provider == null) continue;
      if (await pins.of(provider) == null) {
        _log.warning(
          'Pruned backup kept for the next prune, the pins of an account '
          'holding a copy cannot be read: "${record.filename}"',
        );
        return true;
      }
    }
    return false;
  }

  /// Deletes [record]'s copy [fileId] from the account [accountId], adding
  /// the account to [touched] for one push later. Never throws: a copy that
  /// cannot be reached, that another device has pinned in [pins], or that
  /// its account refuses to delete, is logged (as [what]) and left where it
  /// is.
  Future<void> _deleteCopyIn(
    String accountId,
    String fileId, {
    required BackupRecord record,
    required String what,
    required Set<CloudStorageProvider> touched,
    _AccountPins? pins,
  }) async {
    final CloudStorageProvider? provider;
    try {
      provider = await _copyProviderOrThrow(accountId);
    } catch (e, stack) {
      // The account may well still be connected: say what went wrong.
      _log.warning(
        '$what left, its account could not be looked up: "${record.filename}"',
        error: e,
        stackTrace: stack,
      );
      return;
    }
    if (provider == null && _copyAccountResolver == null) {
      // No roster to ask: nothing confirms the account is gone, so this
      // is still an unreachable copy left behind.
      _log.warning(
        '$what left in an account this device cannot reach: '
        '"${record.filename}"',
      );
      return;
    }
    if (provider == null) {
      // The roster confirms the row gone (signed out here): nothing can
      // delete the copy from this device, so it is no cause for a warning.
      _log.info(
        '$what left in an account no longer connected on this device: '
        '"${record.filename}"',
      );
      return;
    }
    if (pins != null) {
      // Read already by [_heldForPins], which keeps a record whose pins
      // cannot be read; a null here still keeps the copy.
      final pinned = await pins.of(provider);
      if (pinned == null || pinned.contains(backupStem(record.filename))) {
        _log.info('$what left, pinned by another device: "${record.filename}"');
        return;
      }
    }
    try {
      await provider.deleteFile(fileId);
      touched.add(provider);
    } catch (e, stack) {
      _log.warning(
        '$what not deleted: "${record.filename}"',
        error: e,
        stackTrace: stack,
      );
    }
  }

  /// Pushes the extra copies' deletes in each of [accounts], on a backend
  /// that defers them. Never throws: the copies are forgotten either way.
  Future<void> _flushExtraDeletes(Set<CloudStorageProvider> accounts) async {
    for (final provider in accounts) {
      try {
        await flushDeferredWrites(provider);
      } catch (e, stack) {
        _log.warning(
          'Extra backup copy deletes not pushed',
          error: e,
          stackTrace: stack,
        );
      }
    }
  }

  /// [record] downloaded from the first extra copy that can be fetched, in
  /// the order the copies were made; null when none can.
  Future<PreparedBackupFile?> _fetchFromExtra(BackupRecord record) async {
    for (final copy in record.extraCloudCopies) {
      final provider = await _copyProviderFor(copy.accountId);
      if (provider == null) continue;
      try {
        final fetched = await _fetchToTemp(
          record,
          (dest) => provider.downloadToFile(copy.fileId, dest),
        );
        _log.info('Fetched the backup from an extra copy');
        return fetched;
      } catch (e, stack) {
        _log.warning(
          'Extra backup copy could not be fetched, trying the next',
          error: e,
          stackTrace: stack,
        );
      }
    }
    return null;
  }

  /// Re-encryption's first half for the extra copies: uploads [newPath] as
  /// [newName] to each account of [record]'s extra copies, before the record
  /// is committed, so a failure here leaves it intact and resumable.
  ///
  /// [copies] is the record's new list: a copy that could not be replaced
  /// (its account unreachable, or the upload failed) keeps its old id,
  /// marked [ExtraCloudCopy.plaintext] for a later run, and sets
  /// [residual], since a plaintext copy then stays in that account.
  /// [replaced] holds the old copies to delete once the record is committed.
  /// With [onlyPlaintext], only the copies so marked are uploaded again.
  ///
  /// Every account uploaded to is noted in [touched] with [record], even
  /// when the upload overwrote the old copy in place under the same id (a
  /// path-based backend such as Git): the upload is pushed, and the old
  /// bytes dropped from the account's history, by [_resetExtraHistories].
  Future<
    ({
      List<ExtraCloudCopy> copies,
      List<ExtraCloudCopy> replaced,
      bool residual,
    })
  >
  _reuploadExtras(
    BackupRecord record,
    String newPath,
    String newName, {
    required Map<CloudStorageProvider, Set<String>> touched,
    bool onlyPlaintext = false,
  }) async {
    final copies = <ExtraCloudCopy>[];
    final replaced = <ExtraCloudCopy>[];
    var residual = false;
    for (final copy in record.extraCloudCopies) {
      if (onlyPlaintext && !copy.plaintext) {
        copies.add(copy);
        continue;
      }
      final provider = await _copyProviderFor(copy.accountId);
      String? fileId;
      if (provider != null) {
        try {
          fileId = await _uploadToCloud(newPath, newName, via: provider);
        } catch (e, stack) {
          _log.error(
            'Re-encrypt: extra copy could not be replaced: "${record.filename}"',
            error: e,
            stackTrace: stack,
          );
        }
      }
      if (fileId == null) {
        residual = true;
        copies.add(
          ExtraCloudCopy(
            accountId: copy.accountId,
            fileId: copy.fileId,
            plaintext: true,
          ),
        );
        continue;
      }
      touched.putIfAbsent(provider!, () => {}).add(record.id);
      copies.add(ExtraCloudCopy(accountId: copy.accountId, fileId: fileId));
      // Path-based providers reuse the id for the same name: deleting it
      // would remove the copy just uploaded.
      if (fileId != copy.fileId) replaced.add(copy);
    }
    return (copies: copies, replaced: replaced, residual: residual);
  }

  /// Re-encryption for [record], already encrypted on this device, whose
  /// extra copies an earlier run left plaintext: uploads its file again to
  /// those accounts, commits the record and deletes the old copies, noting
  /// each account in [touched] as [_deleteReplacedExtras] does. True when
  /// none is left.
  Future<bool> _reencryptPlaintextExtras(
    BackupRecord record, {
    required Map<CloudStorageProvider, Set<String>> touched,
  }) async {
    final extras = await _reuploadExtras(
      record,
      record.localPath!,
      record.filename,
      touched: touched,
      onlyPlaintext: true,
    );
    await _preferences.changeRecord(
      record.id,
      (stored) => stored.copyWith(extraCloudCopies: extras.copies),
    );
    final deleteFailed = await _deleteReplacedExtras(
      record.id,
      extras.replaced,
      touched: touched,
    );
    return !deleteFailed && !extras.residual;
  }

  /// Re-encryption's second half: deletes the [replaced] plaintext copies
  /// of the record [recordId], noting in [touched] each account deleted from
  /// and the records it held. True when one of them may still be there. The
  /// deletes reach a backend that defers them (Git) only through
  /// [_resetExtraHistories], run once for the whole migration.
  Future<bool> _deleteReplacedExtras(
    String recordId,
    List<ExtraCloudCopy> replaced, {
    required Map<CloudStorageProvider, Set<String>> touched,
  }) async {
    var residual = false;
    for (final copy in replaced) {
      // Reached when it was replaced, but a copy found through the roster
      // is looked up again, and its row may have gone since.
      final provider = await _copyProviderFor(copy.accountId);
      if (provider == null) {
        residual = true;
        _log.error(
          'Re-encrypt: old extra copy no longer reachable, still present',
        );
        continue;
      }
      touched.putIfAbsent(provider, () => {}).add(recordId);
      try {
        await provider.deleteFile(copy.fileId);
      } catch (e, stack) {
        residual = true;
        _log.error(
          'Re-encrypt: old extra copy could not be deleted, still present',
          error: e,
          stackTrace: stack,
        );
      }
    }
    return residual;
  }

  /// Pushes the deletes in each account of [touched] and drops the replaced
  /// copies from the history of an account that keeps one. Returns the
  /// records of every account that failed: their old copies may still be
  /// readable there.
  Future<Set<String>> _resetExtraHistories(
    Map<CloudStorageProvider, Set<String>> touched,
  ) async {
    final exposed = <String>{};
    for (final MapEntry(key: provider, value: records) in touched.entries) {
      try {
        await flushDeferredWrites(provider);
        await resetHistoryNowIfSupported(provider);
      } catch (e, stack) {
        exposed.addAll(records);
        _log.error(
          'Re-encrypt: old extra copies stay in an account or its history',
          error: e,
          stackTrace: stack,
        );
      }
    }
    return exposed;
  }

  /// The providers of the extra accounts this device can reach.
  Iterable<CloudStorageProvider> get _reachableExtraProviders => [
    for (final destination in _extraCopies) ?destination.provider,
  ];
}
