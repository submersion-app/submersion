// Single-pass polling cycle: list active-due subscriptions, fetch each
// manifest, diff against existing `manifestEntry` rows, and apply the
// resulting insert / patch / orphan operations. App-launch + periodic +
// Poll-now scheduling lives in SubscriptionPollerScheduler.
//
// New entries go through the pipeline's resolve-then-insert contract, and
// the pipeline generates the row ids; the partial unique index
// `idx_media_subscription_entry` provides cross-device dedup so duplicate
// inserts on the same `(subscriptionId, entryKey)` are rejected at the DB
// level.
//
// "Changed entries" detection is intentionally simple: build the patched
// `MediaItem` from the existing row and the manifest entry, and skip the
// write only when the result is `==` to the current row. Equality is
// provided by the `Equatable` mixin on `MediaItem`, so the comparison
// ignores nothing. This avoids a verbose field-by-field diff and lets the
// row's `updatedAt` advance only on real changes.
import 'package:drift/drift.dart' show Value;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/synology_nas_rows.dart';
import 'package:submersion/features/media/data/services/dive_link_matcher.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merge.dart';
import 'package:submersion/features/media/data/services/manifest_entry_adoption.dart';
import 'package:submersion/features/media/data/services/manifest_entry_rekey.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/data/services/network_import_targets.dart';
import 'package:submersion/features/media/data/services/synology_album_sync.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// Drives one polling cycle across all active-due manifest subscriptions.
///
/// Each cycle:
///
/// 1. Query [ManifestSubscriptionRepository.listActiveDue] for due rows.
/// 2. Per subscription (error-isolated): fetch the manifest with
///    conditional headers, then dispatch on outcome:
///    - `NotModified` → bump timestamps via `recordPollNotModified`.
///    - `Failure` → record the error and apply the repo's exponential
///      backoff via `recordPollFailure`.
///    - `Success` → diff the parsed entries against existing
///      `manifestEntry` rows for this subscription:
///      - new `entryKey`s → resolve their metadata, match each against the
///        logbook, and insert only the confident matches (already linked).
///      - existing `entryKey`s with changed fields → patch via
///        `MediaRepository.updateMedia`.
///      - DB rows whose `entryKey` is not in the fetched manifest → flip
///        `isOrphaned = true` via `MediaRepository.markOrphaned`. We do
///        not delete: users may have linked these to dives or added notes.
///    - On success completion, call `recordPollSuccess` with the
///      response's `etag` and `lastModified` so the next round can send
///      conditional `If-None-Match` / `If-Modified-Since` headers.
///
/// Errors thrown during a single subscription's poll are caught and
/// logged so one bad feed does not stop other subscriptions from polling.
class SubscriptionPoller {
  SubscriptionPoller({
    required this.subscriptions,
    required this.mediaRepo,
    required this.fetchService,
    required this.pipeline,
    required this.diveLinkMatcher,
    this.activeDiverId,
    this.mergeDuplicates,
    this.mergeAcrossAlbums,
    SynologyNasRows? nasRows,
  }) : nasRows = nasRows ?? SynologyNasRows();

  /// Merges copies of one photo that two albums of a Synology NAS hold
  /// (issue #5983): each pair's `missing` is the copy, `twin` the row that
  /// keeps the photo. Null merges nothing.
  final Future<int> Function(List<CrossAlbumCopy> pairs)? mergeAcrossAlbums;

  /// The rows of the other albums on a Synology NAS (issue #5983).
  final SynologyNasRows nasRows;

  late final _albums = SynologyAlbumSync(
    mediaRepo: mediaRepo,
    subscriptions: subscriptions,
    nasRows: nasRows,
    mergeCopies: mergeAcrossAlbums,
  );

  /// Merges rows earlier polls duplicated (issue #5404): a missing row and
  /// the one active row of the same Synology item. How many it merged.
  /// Null merges nothing.
  final Future<int> Function(List<ManifestDuplicate> pairs)? mergeDuplicates;

  final ManifestSubscriptionRepository subscriptions;
  final MediaRepository mediaRepo;
  final ManifestFetchService fetchService;
  final NetworkFetchPipeline pipeline;
  final DiveLinkMatcher diveLinkMatcher;

  /// The diver whose dives new entries may attach to, read per poll. Null
  /// scopes nothing, which in a multi-diver database could hand a photo to
  /// another diver's dive.
  final String? Function()? activeDiverId;
  final _log = LoggerService.forClass(SubscriptionPoller);

  /// Poll a single subscription right now, ignoring its `nextPollAt`.
  /// Returns `true` if the subscription was found and polled (success, 304,
  /// or recorded failure), `false` if no row matches [subscriptionId].
  ///
  /// Phase 3c seam: needed by the Manifest subscriptions card's "Poll now"
  /// action (Task 7). Mirrors the same error-isolation as [pollAllDue] —
  /// the user can re-trigger from the UI if a transient error occurs.
  Future<bool> pollNow(String subscriptionId, DateTime now) async {
    final sub = await subscriptions.getById(subscriptionId);
    if (sub == null) return false;
    await _pollShared(sub, now);
    return true;
  }

  /// Polls the active albums on the NAS of the share at [manifestUrl],
  /// except [exceptSubscriptionId], without polling further albums from
  /// theirs. Lets an album that still lists a photo take its row over when
  /// the album holding it dropped it or was deleted (issue #5983). Does
  /// nothing for a URL that is no Synology share.
  ///
  /// An album polled here can drop photos in turn (two photos swapped
  /// between two albums). The albums that had their turn before it, and
  /// [exceptSubscriptionId], are then polled once more; what that second
  /// round drops waits for the albums' own polls, so this always ends.
  Future<void> pollOtherAlbumsOnNas(
    String manifestUrl,
    DateTime now, {
    String? exceptSubscriptionId,
  }) async {
    final link = SynologyShareLink.tryParseShareUrl(manifestUrl);
    if (link == null) return;
    final List<ManifestSubscription> albums;
    try {
      albums = [
        for (final s in await subscriptions.listAllActive())
          if (SynologyShareLink.tryParseShareUrl(s.manifestUrl)?.nasKey ==
              link.nasKey)
            s,
      ];
    } on Object catch (e, st) {
      // The hand-over waits for the albums' next poll.
      _log.warning(
        'Could not list the albums to poll',
        error: e,
        stackTrace: st,
      );
      return;
    }
    final others = [
      for (final s in albums)
        if (s.id != exceptSubscriptionId) s,
    ];
    var lastDrop = -1;
    for (final (i, other) in others.indexed) {
      if (await _runAfresh(other.id, now)) lastDrop = i;
    }
    if (lastDrop < 0) return;
    for (final s in [
      ...albums.where((s) => s.id == exceptSubscriptionId),
      ...others.take(lastDrop),
    ]) {
      await _runAfresh(s.id, now);
    }
  }

  /// Run one polling cycle. Returns the number of subscriptions visited
  /// (success + 304 + failure all counted). The caller is responsible for
  /// scheduling the next cycle (Task 12).
  ///
  /// Demo mode polls nothing: the cycle runs on a timer, and demo mode
  /// seals every way data comes in (issue #3708). Neither does a view-only
  /// browser, which adds nothing to the logbook (issue #4165).
  Future<int> pollAllDue(DateTime now) async {
    if (DemoModeGate.instance.isActive) return 0;
    if (ViewOnlyMode.instance.isActive) return 0;
    final due = await subscriptions.listActiveDue(now);
    for (final sub in due) {
      await _pollShared(sub, now);
    }
    return due.length;
  }

  /// Polls running now, by subscription id, shared by every poller in the
  /// process. The scheduler's cycles, Poll now and the password flows can
  /// reach one subscription at the same time, and a provider rebuild makes
  /// a new poller while the old one's cycle still runs; two runs would both
  /// read the same rows and both import the same new entries.
  ///
  /// Each run completes with whether it marked Synology photos missing.
  static final Map<String, Future<bool>> _running = {};

  /// Polls [sub], or joins the poll of it already under way.
  ///
  /// The other albums of the NAS are then polled when this poll marked
  /// photos missing, so an album that still lists one takes it over (issue
  /// #5983). The hand-over starts only once this run has left [_running]:
  /// two albums handing over to each other at the same time would otherwise
  /// each wait for the other's run and never finish.
  Future<void> _pollShared(ManifestSubscription sub, DateTime now) async {
    if (await _runShared(sub, now)) {
      await pollOtherAlbumsOnNas(
        sub.manifestUrl,
        now,
        exceptSubscriptionId: sub.id,
      );
    }
  }

  /// Polls album [subscriptionId] for a hand-over, never joining a poll
  /// that is under way: that one may have read the rows before the photo
  /// was dropped or its album deleted. A poll that begins after the wait has
  /// not, and is joined. Returns whether photos were marked missing; a poll
  /// that was waited for hands over what it dropped by itself.
  Future<bool> _runAfresh(String subscriptionId, DateTime now) async {
    try {
      await _running[subscriptionId];
      // Read again: the album may be gone or paused since it was listed.
      final sub = await subscriptions.getById(subscriptionId);
      if (sub == null || !sub.isActive) return false;
      return await _runShared(sub, now);
    } on Object catch (e, st) {
      _log.warning(
        'Could not hand over to $subscriptionId',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  Future<bool> _runShared(ManifestSubscription sub, DateTime now) {
    final running = _running[sub.id];
    if (running != null) return running;
    late final Future<bool> run;
    run = _pollIsolated(sub, now).whenComplete(() {
      if (identical(_running[sub.id], run)) _running.remove(sub.id);
    });
    _running[sub.id] = run;
    return run;
  }

  /// One subscription's poll, its failure recorded rather than thrown so one
  /// bad feed does not stop the others.
  /// Returns whether the poll marked Synology photos missing.
  Future<bool> _pollIsolated(ManifestSubscription sub, DateTime now) async {
    try {
      return await _pollOne(sub, now);
    } catch (e, st) {
      _log.error(
        'Subscription poll failed: ${sub.id}',
        error: e,
        stackTrace: st,
      );
      try {
        await subscriptions.recordPollFailure(
          sub.id,
          pollIntervalSeconds: sub.pollIntervalSeconds,
          error: '$e',
          now: now,
        );
      } catch (_) {
        // Already in error path; swallow secondary failure.
      }
      return false;
    }
  }

  /// Polls [sub] once. Returns whether the poll marked Synology photos
  /// missing, which another album of the NAS may still list.
  Future<bool> _pollOne(ManifestSubscription sub, DateTime now) async {
    final outcome = await fetchService.fetch(
      Uri.parse(sub.manifestUrl),
      ifNoneMatch: sub.lastEtag,
      ifModifiedSince: sub.lastModified,
      formatOverride: sub.format,
    );
    switch (outcome) {
      case ManifestFetchNotModified():
        await subscriptions.recordPollNotModified(
          sub.id,
          pollIntervalSeconds: sub.pollIntervalSeconds,
          now: now,
        );
      case ManifestFetchFailure():
        // The subscription id, never the URL: a share link carries its code.
        _log.warning(
          'Poll of subscription ${sub.id} failed'
          '${outcome.statusCode == null ? '' : ' (HTTP ${outcome.statusCode})'}'
          ': ${outcome.message}',
        );
        await subscriptions.recordPollFailure(
          sub.id,
          pollIntervalSeconds: sub.pollIntervalSeconds,
          error: outcome.message,
          now: now,
        );
      case ManifestFetchSuccess():
        final warnings = outcome.parsed.warnings;
        if (warnings.isNotEmpty) {
          _log.warning(
            'Poll of subscription ${sub.id}: ${warnings.length} entries '
            'skipped, e.g. ${warnings.take(3).join(' | ')}',
          );
        }
        if (outcome.parsed.entries.isEmpty &&
            !outcome.parsed.confirmedEmpty &&
            await _holdsLiveRows(sub.id)) {
          // A feed that suddenly lists nothing has far more likely changed
          // its format or lost its contents by accident than been emptied
          // on purpose, and taking it at its word marks every photo of the
          // subscription missing on every device. A shared album that also
          // counts no photos was emptied: another album may still list them.
          const error =
              'The feed listed no entries; nothing was marked missing';
          _log.warning('Poll of subscription ${sub.id}: $error');
          await subscriptions.recordPollFailure(
            sub.id,
            pollIntervalSeconds: sub.pollIntervalSeconds,
            error: error,
            now: now,
          );
          return false;
        }
        final droppedShared = await _applyDiff(sub, outcome.parsed, now);
        await _nameAfterAlbum(sub, outcome.parsed.title);
        await subscriptions.recordPollSuccess(
          sub.id,
          pollIntervalSeconds: sub.pollIntervalSeconds,
          etag: outcome.etag,
          lastModified: outcome.lastModified,
          now: now,
        );
        return droppedShared;
    }
    return false;
  }

  /// Gives a shared album's subscription the album's name when it has none,
  /// so the app can tell two albums on one NAS apart (a subscription made
  /// before imports named it, or one whose album could not be read until
  /// its password was entered). A name the user gave is never replaced.
  Future<void> _nameAfterAlbum(ManifestSubscription sub, String? title) async {
    final name = sub.displayName;
    if (name != null && name.isNotEmpty) return;
    if (title == null || title.trim().isEmpty) return;
    if (SynologyShareLink.tryParseShareUrl(sub.manifestUrl) == null) {
      return;
    }
    await subscriptions.updateUrlAndDisplayName(
      sub.id,
      manifestUrl: sub.manifestUrl,
      displayName: title.trim(),
    );
  }

  Future<bool> _holdsLiveRows(String subscriptionId) async {
    final rows = await mediaRepo.getAllBySubscription(subscriptionId);
    return rows.any((m) => !m.isOrphaned);
  }

  /// Returns whether the diff marked Synology photos missing.
  Future<bool> _applyDiff(
    ManifestSubscription sub,
    ManifestParseResult parsed,
    DateTime now,
  ) async {
    final existing = await mediaRepo.getAllBySubscription(sub.id);

    // Walk the manifest. New entries -> pipeline ingest (which inserts +
    // fills metadata). Existing entries -> patch in place if any field
    // changed.
    //
    // An item whose key changed (a corrected capture time rewrites the
    // file, and its key is built from time and size) keeps its row: the
    // row takes the new key instead of being marked missing while the item
    // is imported again without anything recorded on it (issue #5205). A
    // key that passed to another item (a Synology collision suffix moves
    // when a corrected time joins a group) is no match: its row goes stale
    // and its entry is new, so the re-key pairs each row by item.
    final match = matchManifestEntries(existing, parsed.entries);
    final rekeys = match.rekeys;
    final rekeyedIds = {for (final r in rekeys.rekeyed) r.row.id};
    if (rekeys.rekeyed.isNotEmpty) {
      _log.info(
        'Polled ${sub.id}: ${rekeys.rekeyed.length} entries came back '
        'under a new key and kept their rows',
      );
    }

    // A row whose key passed to another item gives it up before anything
    // is written under it: the unique (subscription, entry key) index of a
    // database upgraded through v95 refuses the row taking the key, or the
    // entry imported under it, while the old holder still has it. In a
    // swap the holder is itself re-keyed below, after the key it takes has
    // been given up in turn.
    for (final row in match.displaced) {
      await mediaRepo.updateManifestFields(
        row,
        row.copyWith(entryKey: releasedEntryKey(row.id)),
      );
    }

    await _updateRows([...match.present, ...rekeys.rekeyed]);

    // Removed entries: present in DB, absent from the new manifest body
    // (or listed under a key that passed to another item) and not re-keyed.
    //
    // A row another album of the NAS gave its URL (it still lists the photo
    // this one dropped) is that album's to mark missing.
    final share = SynologyShareLink.tryParseShareUrl(sub.manifestUrl);
    final lenders = share == null
        ? const <String>{}
        : (await _albums.activeCodes()).difference({share.code});
    var droppedShared = false;
    for (final m in existing) {
      if (rekeyedIds.contains(m.id)) continue;
      if (match.staleIds.contains(m.id) && !m.isOrphaned) {
        if (lenders.contains(synologyShareCodeOf(m))) continue;
        await mediaRepo.markOrphaned(m.id, true);
        final url = m.url;
        if (url != null && synologyNasItemIdentity(url) != null) {
          droppedShared = true;
        }
      }
    }

    if (share != null) {
      final lent = await _albums.reviewLentRows(sub.id, share, parsed.entries);
      await _updateRows(lent.shown);
      if (lent.dropped) droppedShared = true;
    }

    await _mergeDuplicates(sub.id);
    if (share != null) await _albums.mergeAcrossAlbums(share);

    // Fresh entries are resolved first and inserted only against a
    // confident dive match: nobody is here to pick a dive, and a row with
    // no dive has no place in the library. Anything skipped is still absent
    // from the DB, so the next poll sees it as new and tries again.
    //
    // Rows a deleted subscription left at the same URLs are taken over first:
    // they already carry a dive, and importing them again would show every
    // photo twice.
    final plan = await planManifestAdoption(mediaRepo, rekeys.remaining);
    final adopted = await applyManifestAdoption(mediaRepo, plan, sub.id);
    if (adopted > 0) {
      _log.info('Polled ${sub.id}: took over $adopted detached entries');
    }
    // A photo another album of the same NAS holds is not imported again;
    // one that album dropped, or a deleted album left, is taken over
    // (issue #5983).
    var fresh = plan.fresh;
    if (share != null) {
      final claimed = await _albums.claim(
        sub.id,
        share,
        plan.fresh,
        diverId: activeDiverId?.call(),
      );
      await _updateRows(claimed.taken);
      fresh = claimed.fresh;
    }
    if (fresh.isNotEmpty) {
      final resolved = await pipeline.resolveManifestEntries(fresh);
      final decided = await requestsForConfidentMatches(
        resolved,
        diveLinkMatcher,
        diverId: activeDiverId?.call(),
      );
      final ids = await pipeline.insertResolved(
        decided.requests,
        subscriptionId: sub.id,
      );
      _log.info(
        'Polled ${sub.id} at ${now.toIso8601String()}: '
        '${ids.length} new entries inserted, ${decided.skipped} skipped '
        '(no confident dive)',
      );
    }
    if (share != null) {
      await _updateRows(
        await _albums.restoreLostRows(sub.id, share, parsed.entries),
      );
    }
    return droppedShared;
  }

  /// Writes what the feed now says about each entry over the row that
  /// stands for it, and moves a photo whose capture time it corrected to the
  /// dive it belongs on.
  Future<void> _updateRows(
    List<({MediaItem row, ManifestEntry entry})> rows,
  ) async {
    final moves = <String, List<({String id, String? fromDiveId})>>{};
    for (final (row: existingRow, :entry) in rows) {
      final patched = _patchedFrom(existingRow, entry);
      if (patched != existingRow) {
        // Only the feed's columns, and only those it changed: the rows were
        // read before this loop's lookups, and a whole-row write would roll
        // back a move or an edit the user made meanwhile.
        await mediaRepo.updateManifestFields(existingRow, patched);
      }
      final target = await _diveForNewTime(existingRow, patched);
      if (target != null) {
        moves.putIfAbsent(target, () => []).add((
          id: existingRow.id,
          fromDiveId: existingRow.diveId,
        ));
      }
      // A row that was previously orphaned (because the manifest had dropped
      // it) is no longer orphaned now that it reappeared. Its own writer,
      // not a field on the patch above: updateMedia writes user fields from
      // a snapshot read before this poll's network round-trip, so it must
      // not carry verification facts.
      //
      // Only when THIS POLL'S SNAPSHOT saw it orphaned, and only while the
      // row still carries the verification stamp that snapshot saw. The
      // rows are read after the manifest fetch returns, but this loop then
      // awaits its way through every entry, so a verifier has room to land
      // in between and its newer, better-informed verdict must not be
      // reversed and republished under a fresh verification clock. The flag
      // alone cannot detect one: a verifier RE-CONFIRMING "orphaned" leaves
      // the flag exactly where the snapshot found it, and moves only the
      // date. A snapshot that already said "not orphaned" has nothing to
      // clear, and a stamp that moved leaves the row to the next poll.
      if (existingRow.isOrphaned) {
        await mediaRepo.markOrphaned(
          existingRow.id,
          false,
          ifLastVerifiedAt: Value(existingRow.lastVerifiedAt),
        );
      }
    }

    // The poll's moves are one background operation in the change log, not
    // a "Move media" per photo the diver never made.
    //
    // The moves were decided from the snapshot read before this poll's
    // lookups, so each one is made only while the row is still on the dive
    // that snapshot saw, checked in the write itself: a photo the user moved
    // meanwhile keeps the user's choice.
    if (moves.isNotEmpty) {
      await ChangeLogScope.automatic(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.moveMedia,
        body: () async {
          for (final MapEntry(key: diveId, value: rows) in moves.entries) {
            await mediaRepo.reassignMediaToDiveIfStillOn({
              for (final r in rows) r.id: r.fromDiveId,
            }, diveId);
          }
        },
      );
    }
  }

  /// Merges the subscription's rows an earlier poll duplicated, read after
  /// this poll's re-keys and missing marks. A merge that fails costs only
  /// the merge: the poll goes on, and the next one tries again.
  Future<void> _mergeDuplicates(String subscriptionId) async {
    final merge = mergeDuplicates;
    if (merge == null) return;
    try {
      final pairs = findManifestDuplicates(
        await mediaRepo.getAllBySubscription(subscriptionId),
      );
      if (pairs.isEmpty) return;
      final merged = await merge(pairs);
      _log.info(
        'Polled $subscriptionId: merged $merged of ${pairs.length} '
        'duplicated rows',
      );
    } on Object catch (e, stack) {
      _log.warning(
        'Could not merge duplicated rows of $subscriptionId',
        error: e,
        stackTrace: stack,
      );
    }
  }

  /// [row] with what [entry] says about it now, under [entry]'s key.
  static MediaItem _patchedFrom(MediaItem row, ManifestEntry entry) =>
      row.copyWith(
        entryKey: entry.entryKey,
        url: entry.url,
        takenAt: entry.takenAt ?? row.takenAt,
        caption: entry.caption ?? row.caption,
        latitude: entry.latitude ?? row.latitude,
        longitude: entry.longitude ?? row.longitude,
        width: entry.width ?? row.width,
        height: entry.height ?? row.height,
        durationSeconds: entry.durationSeconds ?? row.durationSeconds,
        // Filled in when the row has none (rows from before the feed sent
        // one); a name the row already carries is left alone.
        originalFilename: row.originalFilename ?? entry.filename,
      );

  /// The dive a photo whose capture time the feed corrected belongs on
  /// now, or null to leave it where it is.
  ///
  /// A photo moves only while it sits where its old time put it: on a dive,
  /// confidently matched by that time. Anything else is the user's choice
  /// and stays: a photo moved to another dive by hand, one with a pinned
  /// time (that means "here", whatever the clock says), a site's or an
  /// item's photo. It moves only to a dive its new time matches confidently,
  /// among the dives of the diver its dive belongs to, so a time shift never
  /// hands one diver's photo to a buddy's overlapping dive.
  ///
  /// Its place on the dive's profile follows without help: the move drops
  /// the enrichment of the dive it leaves, and DiveMediaEnricher recomputes
  /// enrichment that disagrees with the capture time when the dive's media
  /// renders.
  Future<String?> _diveForNewTime(MediaItem before, MediaItem after) async {
    final diveId = before.diveId;
    if (diveId == null || before.manualElapsedSeconds != null) return null;
    // Milliseconds: what the row stores. A feed time with microseconds
    // would otherwise differ from its own stored value on every poll.
    if (after.takenAt.millisecondsSinceEpoch ==
        before.takenAt.millisecondsSinceEpoch) {
      return null;
    }
    try {
      final owner = await diveLinkMatcher.diverOf(diveId);
      final diverId = owner ?? activeDiverId?.call();
      final was = await diveLinkMatcher.match(before.takenAt, diverId: diverId);
      if (was.kind != TimestampMatchKind.confident || was.diveId != diveId) {
        return null;
      }
      final now = await diveLinkMatcher.match(after.takenAt, diverId: diverId);
      final target = now.diveId;
      if (now.kind != TimestampMatchKind.confident || target == null) {
        return null;
      }
      if (target == diveId) return null;
      // The target must belong to the same diver as the dive it leaves; a
      // lookup that could not be scoped (no owner, no active diver) would
      // otherwise reach a buddy's dive. Two dives without a diver (a
      // logbook kept before divers were added) are the same diver.
      if (await diveLinkMatcher.diverOf(target) != owner) return null;
      return target;
    } catch (e, st) {
      _log.warning(
        'Dive lookup for ${before.id} failed; it stays on its dive',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }
}
