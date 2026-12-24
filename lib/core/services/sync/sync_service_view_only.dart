part of 'sync_service.dart';

/// Rolls a whole re-read back: a record in it could not be applied.
class _WholeReadFailed implements Exception {
  const _WholeReadFailed(this.records);

  final int records;

  @override
  String toString() => '$records records could not be applied';
}

/// How a view-only browser (issue #4165) follows the library in its store.
///
/// It reads what each device published and applies it through the same merge
/// as any sync. It never writes to the store: no publish, no marker repair,
/// no retirement, no rebuild. What it saves here carries the oldest clock
/// (`SyncRepository`), so the store's copy wins.
extension SyncServiceViewOnly on SyncService {
  /// Other devices do not know this browser is reading, so they do not wait
  /// for it before they clear a deletion record. They keep one for at least
  /// [SyncLiveness.gcFloorMillis] (30 days), so a browser away for less than
  /// this has seen every deletion.
  static const wholeReadAfter = Duration(days: 21);

  /// A whole re-read downloads the library, often hundreds of megabytes. One
  /// that was refused over files the store still holds unchanged is not
  /// repeated at every update, but once in this long, or when the diver asks
  /// for an update (which forgets the refusal).
  static const damagedReadAgainAfter = Duration(days: 1);

  /// Brings the logbook up to date, or says why part of it is not
  /// ([SyncResult.behind]).
  Future<SyncResult> viewOnlyUpdate() =>
      trustedWrites(TrustedWriter.sync, () async {
        try {
          return await _viewOnlyRun();
        } catch (e, stackTrace) {
          return _runFailure(e, stackTrace);
        } finally {
          await _settleArrivals();
        }
      });

  /// Whether the changes this browser has not read can no longer all be read,
  /// so that only the whole library shows what is in it:
  ///
  /// * the store holds another library ([epochId]) than the one read here;
  /// * a device's full copy starts more than two past the last change read
  ///   from it. The changes in between are gone, with any deletion that was
  ///   published and cleared again in them. Two past is a device folding its
  ///   log: it writes a change and then the full copy in one run, from the
  ///   same deletion records, so the copy holds all that the change did.
  @visibleForTesting
  static bool missedChanges({
    required String? acceptedEpochId,
    required String? epochId,
    required Iterable<({int? baseSeq, int lastSeqRead})> devices,
  }) =>
      acceptedEpochId != epochId ||
      devices.any((d) => (d.baseSeq ?? 0) > d.lastSeqRead + 2);

  Future<SyncResult> _viewOnlyRun() async {
    _runPull = null;
    final cloud = _cloudProvider;
    if (cloud == null) {
      return SyncResult(
        status: SyncResultStatus.error,
        message: _l10n.settings_cloudSync_result_noProvider,
      );
    }
    final provider = ReadOnlyCloudStorageProvider(cloud);
    final providerId = provider.providerId;
    _reportProgress(
      SyncPhase.preparing,
      0.0,
      _l10n.settings_cloudSync_progress_preparing,
    );
    if (!await provider.isAuthenticated()) {
      return SyncResult(
        status: SyncResultStatus.authError,
        message: _l10n.settings_cloudSync_result_notAuthenticated,
      );
    }
    await _syncRepository.ensureSyncClockConfigured();
    // Marks from before the browser became view only: nothing here waits to
    // be published, and a mark can hold a row back from the store's copy.
    await _syncRepository.clearAllSyncRecords();

    final LibraryEpochMarker? marker;
    try {
      marker = await readLibraryEpochMarker(provider);
    } on FormatException catch (e) {
      _log.warning('Library epoch marker unreadable; keeping this view: $e');
      return _behind(ViewOnlyBehind.incomplete);
    }
    final accepted =
        await _syncRepository.getLastAcceptedEpochId() ??
        _epochStore?.lastAcceptedEpochId;
    // A marker that went missing is another device's to put back.
    final epochId = marker?.epochId ?? accepted;
    final folderId = await provider.getOrCreateSyncFolder();
    final cursors = await PeerCursorStore(
      DatabaseService.instance.database,
    ).allForProvider(providerId);
    final lastComplete = await _syncRepository.getLastSyncTime(
      forProvider: providerId,
    );

    final noRecords = cursors.isEmpty && lastComplete == null;
    if (noRecords && !await _holdsLogbook()) {
      await _acceptEpoch(marker);
      return _viewOnlyPull(provider, folderId, marker?.epochId);
    }
    final files = await provider.listFiles(
      folderId: folderId,
      namePattern: ChangesetLogLayout.prefix,
    );
    final live = await _readLiveManifests(provider, files, _retiredIn(files));
    if (live.locked) return _lockedOut();
    final lastRead = {
      for (final c in cursors) c.peerDeviceId: c.lastSeqApplied,
    };
    // A logbook with no record of where it came from is another library's:
    // the records go when the browser's Google client id moves to another
    // project (SyncedGoogleProject). The one here now takes its place, since
    // merging would mix the two.
    final missed =
        noRecords ||
        missedChanges(
          acceptedEpochId: accepted,
          epochId: epochId,
          devices: [
            for (final m in live.manifests.values)
              if (m.epochId == epochId)
                if (lastRead[m.deviceId] case final read?)
                  (baseSeq: m.baseSeq, lastSeqRead: read),
          ],
        );
    if (!missed) {
      // An update that never finished counts from its first partial one.
      final readSince =
          lastComplete ??
          DateTime.fromMillisecondsSinceEpoch(
            cursors.map((c) => c.updatedAt).reduce(min),
          );
      final tooLongAgo =
          DateTime.now().difference(readSince) >
          SyncServiceViewOnly.wholeReadAfter;
      if (!tooLongAgo) {
        return _viewOnlyPull(provider, folderId, epochId, files: files);
      }
    }

    final stored = _storedFiles(files, live.manifests.values, epochId);
    final whole = stored != null && !_refusedBefore(stored)
        ? await _readWholeLibrary(
            provider,
            keptEpochId: accepted,
            stored: stored,
          )
        : _behind(ViewOnlyBehind.incomplete);
    if (missed || !whole.isSuccess || whole.behind == null) return whole;
    // Only time asked for the whole library, and no change was missed. A
    // device whose files stay damaged must not stop the others' changes from
    // arriving, but a deletion may still be missing.
    return _viewOnlyPull(
      provider,
      folderId,
      epochId,
      files: files,
      behind: whole.behind,
    );
  }

  /// Whether an update has filled this browser before. View only is chosen
  /// before there is a diver, so any diver or dive came from a library.
  static Future<bool> _holdsLogbook() async {
    final row = await DatabaseService.instance.database
        .customSelect(
          'SELECT EXISTS (SELECT 1 FROM divers) '
          'OR EXISTS (SELECT 1 FROM dives) AS held',
        )
        .getSingle();
    return row.read<bool>('held');
  }

  /// Everything the devices of [epochId] say they published, by name, with
  /// what the store says of each file; null when it does not list them all.
  /// Checked first: downloading a library only to refuse it would repeat at
  /// every update.
  static Map<String, String>? _storedFiles(
    List<CloudFileInfo> files,
    Iterable<SyncManifest> manifests,
    String? epochId,
  ) {
    final listed = {
      for (final f in files)
        f.name: '${f.modifiedTime.millisecondsSinceEpoch}/${f.sizeBytes}',
    };
    final stored = <String, String>{};
    for (final m in manifests.where((m) => m.epochId == epochId)) {
      final fullCopy = _fullCopyOf(m);
      if (m.baseSeq != null && fullCopy.isEmpty) return null;
      for (final name in [
        ...fullCopy,
        for (var seq = (m.baseSeq ?? 0) + 1; seq <= m.headSeq; seq++)
          ChangesetLogLayout.changesetName(m.deviceId, seq),
      ]) {
        final about = listed[name];
        if (about == null) return null;
        stored[name] = about;
      }
    }
    return stored;
  }

  /// The names of the files that hold [manifest]'s full copy.
  static Set<String> _fullCopyOf(SyncManifest manifest) => {
    if (manifest.baseSeq case final baseSeq?)
      for (var part = 0; part < (manifest.basePartCount ?? 0); part++)
        ChangesetLogLayout.basePartName(manifest.deviceId, baseSeq, part),
  };

  /// Whether the last whole re-read was refused over files that are still
  /// in [stored], unchanged.
  bool _refusedBefore(Map<String, String> stored) {
    final refused = _epochStore?.refusedRead;
    if (refused == null) return false;
    final age = DateTime.now().difference(refused.at);
    return !age.isNegative &&
        age < SyncServiceViewOnly.damagedReadAgainAfter &&
        refused.files.entries.every((f) => stored[f.key] == f.value);
  }

  /// Remembers that a whole re-read was refused over [names]; with none,
  /// there is nothing to wait for.
  Future<void> _rememberRefused(
    Iterable<String> names,
    Map<String, String> stored,
  ) async {
    final files = {for (final name in names) name: ?stored[name]};
    await _epochStore?.setRefusedRead(
      files.isEmpty ? null : (at: DateTime.now(), files: files),
    );
  }

  static Set<String> _retiredIn(List<CloudFileInfo> files) => {
    for (final f in files)
      if (ChangesetLogLayout.isRetiredMarker(f.name))
        ?ChangesetLogLayout.deviceIdOf(f.name),
  };

  /// The changes since the last update, or the whole library the first time.
  /// With [behind] the update does not count as complete even when every
  /// change arrived.
  Future<SyncResult> _viewOnlyPull(
    CloudStorageProvider provider,
    String folderId,
    String? epochId, {
    List<CloudFileInfo>? files,
    ViewOnlyBehind? behind,
  }) async {
    if (_retired) return _superseded('before the pull');
    _reportProgress(
      SyncPhase.downloading,
      0.4,
      _l10n.settings_cloudSync_progress_pulling,
    );
    var records = 0;
    var failed = 0;
    void count(_MergeResult r) {
      records += r.recordsApplied;
      failed += r.recordsFailed;
    }

    // No last sync time goes into the merge: it only tells an edit made here
    // from the store's, and there are none.
    final pull = await _changesetReader.pull(
      provider: provider,
      selfDeviceId: await _syncRepository.getDeviceId(),
      folderId: folderId,
      currentEpochId: epochId,
      preListedFiles: files,
      peerNames: _peerNames,
      onPeerManifest: (manifest) => _recordWriterSchema(
        manifest.deviceId,
        manifest.writerSchemaVersion ?? manifest.schemaVersion,
      ),
      apply: (payload) async => count(await _applyRemotePayload(payload, null)),
      onBaseDownloadProgress: (manifest, downloaded, total) => _reportProgress(
        SyncPhase.downloading,
        0.4 + 0.3 * (downloaded / total),
        _l10n.settings_cloudSync_progress_downloadingLibrary(downloaded, total),
      ),
      applyBaseFile: (path, manifest) async => count(
        await _applyRemoteBaseFile(
          path,
          null,
          peerDeviceId: manifest.deviceId,
          onProgress: (fraction) => _reportImporting(0.7 + 0.3 * fraction),
        ),
      ),
    );
    _runPull = (records: records, conflicts: 0);
    await _sweepPeerTankLabels();

    if (pull.newerSchemaPeerDeviceIds.isNotEmpty) {
      return _behind(
        ViewOnlyBehind.newerVersion,
        records: records,
        newer: pull.newerSchemaPeerDeviceIds,
        newerNames: pull.newerSchemaPeerNames,
      );
    }
    if (failed > 0 ||
        pull.readFailedPeerDeviceIds.isNotEmpty ||
        pull.incompletePeerDeviceIds.isNotEmpty) {
      return _behind(ViewOnlyBehind.incomplete, records: records);
    }
    if (behind != null) return _behind(behind, records: records);
    final now = DateTime.now();
    await _syncRepository.updateLastSyncTime(
      now,
      providerId: provider.providerId,
    );
    return _complete(records, now);
  }

  /// Reads the whole library again and drops what is no longer in it.
  ///
  /// Everything is downloaded and checked first. Then one transaction empties
  /// the library and merges every device's log into it, as a first update
  /// would, so deletions and the newest edits decide what is there. When
  /// anything is missing or fails, nothing changes. [stored] is what
  /// [_storedFiles] gave.
  Future<SyncResult> _readWholeLibrary(
    CloudStorageProvider provider, {
    required String? keptEpochId,
    required Map<String, String> stored,
  }) async {
    _reportProgress(
      SyncPhase.downloading,
      0.2,
      _l10n.settings_cloudSync_progress_pulling,
    );
    final step = await _prepareLibrary(toMerge: true, keptEpochId: keptEpochId);
    final prepared = step.prepared;
    if (prepared == null) {
      final refused = step.refused!;
      _log.info('Whole re-read refused: ${refused.outcome.name}');
      await _rememberRefused(refused.unreadFiles, stored);
      return switch (refused.outcome) {
        ReplaceJoinOutcome.needsPassphrase => _lockedOut(),
        ReplaceJoinOutcome.newerSchema => _behind(
          ViewOnlyBehind.newerVersion,
          newer: refused.newerSchemaPeerNames.keys.toSet(),
          newerNames: refused.newerSchemaPeerNames,
        ),
        _ => _behind(ViewOnlyBehind.incomplete),
      };
    }
    final marker = prepared.marker;
    final now = DateTime.now();
    var records = 0;
    try {
      if (_retired) return _superseded('before the re-read');
      await _expectArrivals();
      final db = DatabaseService.instance.database;
      await ChangeLogScope.suppressed<void>(
        db,
        label: ChangeLogLabels.libraryReplaced,
        source: ChangeLogSource.sync,
        lease: kChangeLogLongLease,
        body: () => _serializer.applyInDeferredFkTransaction(() async {
          final roster = await db.select(db.connectedAccounts).get();
          await _clearForRefill();
          var failed = 0;
          void count(_MergeResult r) {
            records += r.recordsApplied;
            failed += r.recordsFailed;
          }

          for (final (i, path) in prepared.baseFilePaths.indexed) {
            count(
              await _applyRemoteBaseFileInner(
                path,
                null,
                onProgress: (fraction) => _reportImporting(
                  0.5 + 0.5 * (i + fraction) / prepared.baseFilePaths.length,
                ),
              ),
            );
          }
          for (final changeset in prepared.changesets) {
            count(await _applyPayloadRows(changeset, null));
          }
          if (failed > 0) throw _WholeReadFailed(failed);
          await _clearRereadTankLabels(db);
          await _putBackAccounts(db, roster);
          final store = PeerCursorStore(db);
          await store.resetForProvider(provider.providerId);
          for (final c in prepared.cursors) {
            await store.upsert(
              peerDeviceId: c.deviceId,
              provider: provider.providerId,
              baseSeqApplied: c.baseSeq,
              lastSeqApplied: c.appliedThrough,
            );
          }
          await _syncRepository.updateLastSyncTime(
            now,
            providerId: provider.providerId,
          );
        }),
      );
    } on _WholeReadFailed catch (e) {
      _log.warning('Whole re-read undone: $e');
      await _rememberRefused(stored.keys, stored);
      return _behind(ViewOnlyBehind.incomplete);
    } finally {
      _serializer.endAdoptRefill();
      await prepared.dispose();
    }
    await _epochStore?.setRefusedRead(null);
    if (marker != null) await _acceptEpoch(marker);
    return _complete(records, now);
  }

  /// Clears the transmitter labels an older device filed as cylinder names,
  /// now that every device's transmitters are here: one can arrive after the
  /// cylinder it names. [_sweepPeerTankLabels] cannot do it here, as it goes
  /// by the change log and a re-read writes none. Every row is new, so the
  /// rows' own clocks decide, as they do for a first update. Best-effort, as
  /// that clear is.
  Future<void> _clearRereadTankLabels(AppDatabase db) async {
    try {
      await clearTransmitterLabelTankNames(db, writerSchemas: _writerSchemas);
    } catch (e, st) {
      _log.warning(
        'Clearing transmitter labels after a re-read failed (non-fatal)',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Remembers which library is being read, in both places a sync looks.
  Future<void> _acceptEpoch(LibraryEpochMarker? marker) async {
    await _syncRepository.setLastAcceptedEpochId(marker?.epochId);
    await _epochStore?.setLastAccepted(marker);
  }

  void _reportImporting(double progress) => _reportProgress(
    SyncPhase.downloading,
    progress,
    _l10n.settings_cloudSync_progress_importingLibrary(
      (progress * 100).round(),
    ),
  );

  SyncResult _lockedOut() => SyncResult(
    status: SyncResultStatus.awaitingPassphrase,
    message: _l10n.settings_cloudSync_result_epochMarkerEncrypted,
  );

  SyncResult _behind(
    ViewOnlyBehind behind, {
    int records = 0,
    Set<String> newer = const {},
    Map<String, String> newerNames = const {},
  }) => SyncResult(
    status: SyncResultStatus.success,
    recordsSynced: records,
    newerSchemaPeerDeviceIds: newer,
    newerSchemaPeerNames: newerNames,
    behind: behind,
  );

  SyncResult _complete(int records, DateTime at) {
    _reportProgress(
      SyncPhase.complete,
      1.0,
      _l10n.settings_cloudSync_status_syncComplete,
    );
    return SyncResult(
      status: SyncResultStatus.success,
      recordsSynced: records,
      lastSyncTime: at,
    );
  }
}
