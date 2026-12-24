import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/safety_finding_identity.dart';

/// Persistence for post-dive safety reviews.
///
/// dive_safety_reviews is the "analyzed" marker (one row per analyzed dive);
/// dive_safety_findings holds the observations. Both are children of dives
/// that sync on their own: every write marks the row itself pending, and a
/// finding that stops firing is tombstoned. A recompute diffs against the
/// stored findings rather than replacing them (see [saveReview]).
class SafetyFindingsRepository {
  // Lazy getter (not a captured instance) so a restore that swaps the
  // DatabaseService database is picked up, matching DiveRepository.
  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  SafetyFindingsRepository({AppDatabase? db, SyncRepository? syncRepository})
    : _dbOverride = db,
      _syncRepository = syncRepository ?? SyncRepository();

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  Future<SafetyReview?> getReview(String diveId) async {
    final marker = await (_db.select(
      _db.diveSafetyReviews,
    )..where((t) => t.diveId.equals(diveId))).getSingleOrNull();
    if (marker == null) return null;
    final rows =
        await (_db.select(_db.diveSafetyFindings)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.startTimestamp)]))
            .get();
    return SafetyReview(
      diveId: diveId,
      engineVersion: marker.engineVersion,
      reviewedAt: DateTime.fromMillisecondsSinceEpoch(marker.reviewedAt),
      inputsHash: marker.inputsHash,
      // Skip rows whose rule_id does not round-trip to a known SafetyRuleId:
      // an unknown value can only come from a newer app/sync payload, and
      // coercing it to a default rule would surface misleading UI text
      // (_toDomain returns null for such rows).
      findings: [for (final row in rows) ?_toDomain(row)],
    );
  }

  /// Saves [review] by diffing it against the stored findings, and returns
  /// what is now stored.
  ///
  /// A computed finding with the same key as a stored one (rule, span and
  /// ordinal; see [safetyFindingKeys]) is the same finding: it keeps its id,
  /// dismissal and creation time, and is written only when its severity,
  /// value or engine version changed. A recompute that reaches the same
  /// findings therefore writes no finding row and mints no tombstone
  /// (#1926). Stored rows that no longer fire are deleted and tombstoned;
  /// rows whose rule this build does not know came from a newer peer and
  /// are never touched.
  Future<SafetyReview> saveReview(
    SafetyReview review,
  ) => trustedWrites(TrustedWriter.computedResult, () async {
    final reviewedAtMs = review.reviewedAt.millisecondsSinceEpoch;
    final persisted = <SafetyFinding>[];
    await _db.transaction(() async {
      final stored =
          await (_db.select(_db.diveSafetyFindings)
                ..where((t) => t.diveId.equals(review.diveId))
                ..orderBy([
                  (t) => OrderingTerm.asc(t.startTimestamp),
                  (t) => OrderingTerm.asc(t.id),
                ]))
              .get();
      final known = [
        for (final row in stored)
          if (SafetyRuleId.fromDbValue(row.ruleId) != null) row,
      ];
      final storedKeys = safetyFindingKeys([
        for (final r in known)
          (
            ruleId: r.ruleId,
            start: r.startTimestamp,
            end: r.endTimestamp,
            value: r.value,
            severity: r.severity,
          ),
      ]);
      final storedByKey = {
        for (var i = 0; i < known.length; i++) storedKeys[i]: known[i],
      };
      final computedKeys = safetyFindingKeys([
        for (final f in review.findings)
          (
            ruleId: f.ruleId.dbValue,
            start: f.startTimestamp,
            end: f.endTimestamp,
            value: f.value,
            severity: f.severity.dbValue,
          ),
      ]);

      // The stored row each computed finding keeps, decided before any
      // metadata moves between rows.
      final keptRows = [
        for (var i = 0; i < review.findings.length; i++)
          storedByKey[computedKeys[i]],
      ];
      final keptIds = {
        for (final r in keptRows)
          if (r != null) r.id,
      };

      // Two devices that reviewed a dive before ids were deterministic left
      // the same finding under two random ids. The diff keeps one (the
      // lowest id, so every device keeps the same one) and drops the other,
      // and a dismissal made on the dropped copy moves to the kept one. Only
      // from a copy of the same finding (rule, span, value and severity): a
      // separate finding that happens to share the span keeps its own state.
      final droppedDismissals = <(String, int?, int?, double?, String), int>{};
      for (final r in known) {
        final at = r.dismissedAt;
        if (at == null || keptIds.contains(r.id)) continue;
        droppedDismissals.update(
          (r.ruleId, r.startTimestamp, r.endTimestamp, r.value, r.severity),
          (earliest) => at < earliest ? at : earliest,
          ifAbsent: () => at,
        );
      }

      final matched = <String>{};
      final updates = <(String, SafetyFinding, int?)>[];
      final inserts = <SafetyFinding>[];
      // Where each insert sits in [persisted], so a renamed one is replaced
      // there even when it shares an id with a kept row.
      final insertSlots = <int>[];
      for (var i = 0; i < review.findings.length; i++) {
        final computed = review.findings[i];
        final old = keptRows[i];
        if (old == null) {
          inserts.add(computed);
          insertSlots.add(persisted.length);
          persisted.add(computed);
          continue;
        }
        matched.add(old.id);
        final dismissedAt =
            old.dismissedAt ??
            droppedDismissals[(
              old.ruleId,
              old.startTimestamp,
              old.endTimestamp,
              old.value,
              old.severity,
            )];
        persisted.add(
          SafetyFinding(
            id: old.id,
            diveId: review.diveId,
            ruleId: computed.ruleId,
            severity: computed.severity,
            startTimestamp: computed.startTimestamp,
            endTimestamp: computed.endTimestamp,
            value: computed.value,
            engineVersion: computed.engineVersion,
            dismissedAt: dismissedAt == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(dismissedAt),
            createdAt: DateTime.fromMillisecondsSinceEpoch(old.createdAt),
          ),
        );
        if (old.severity != computed.severity.dbValue ||
            old.value != computed.value ||
            old.engineVersion != computed.engineVersion ||
            old.dismissedAt != dismissedAt) {
          updates.add((old.id, computed, dismissedAt));
        }
      }

      // An insert never takes the id of a row that stays. A kept row can
      // hold the deterministic id of another ordinal (its value moved past a
      // sibling's since it was minted), so the new finding takes the lowest
      // free ordinal's id instead; every device resolves it the same way.
      final taken = {...matched};
      for (var k = 0; k < inserts.length; k++) {
        final f = inserts[k];
        if (!taken.contains(f.id)) {
          taken.add(f.id);
          continue;
        }
        var ordinal = 0;
        String id;
        do {
          id = safetyFindingId(review.diveId, (
            f.ruleId.dbValue,
            f.startTimestamp,
            f.endTimestamp,
            ordinal++,
          ));
        } while (taken.contains(id));
        taken.add(id);
        inserts[k] = f.copyWith(id: id);
        persisted[insertSlots[k]] = inserts[k];
      }

      // Deletes first, so an insert never meets a row that is about to go.
      final gone = [
        for (final r in known)
          if (!matched.contains(r.id)) r.id,
      ];
      if (gone.isNotEmpty) {
        await (_db.delete(
          _db.diveSafetyFindings,
        )..where((t) => t.id.isIn(gone))).go();
        await _syncRepository.logDeletions(
          entityType: 'diveSafetyFindings',
          recordIds: gone,
        );
      }

      for (final (id, computed, dismissedAt) in updates) {
        await (_db.update(
          _db.diveSafetyFindings,
        )..where((t) => t.id.equals(id))).write(
          DiveSafetyFindingsCompanion(
            severity: Value(computed.severity.dbValue),
            value: Value(computed.value),
            engineVersion: Value(computed.engineVersion),
            dismissedAt: Value(dismissedAt),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'diveSafetyFindings',
          recordId: id,
          localUpdatedAt: reviewedAtMs,
        );
      }

      for (final finding in inserts) {
        await _db
            .into(_db.diveSafetyFindings)
            .insert(
              DiveSafetyFindingsCompanion.insert(
                id: finding.id,
                diveId: review.diveId,
                ruleId: finding.ruleId.dbValue,
                severity: finding.severity.dbValue,
                startTimestamp: Value(finding.startTimestamp),
                endTimestamp: Value(finding.endTimestamp),
                value: Value(finding.value),
                engineVersion: finding.engineVersion,
                dismissedAt: Value(finding.dismissedAt?.millisecondsSinceEpoch),
                createdAt: finding.createdAt.millisecondsSinceEpoch,
              ),
            );
        // Ids are deterministic, so a finding that stopped firing (and was
        // tombstoned) returns under the same id. Left in place, that
        // tombstone would ride the next changeset beside the row and delete
        // it on every peer.
        await _syncRepository.removeDeletion(
          entityType: 'diveSafetyFindings',
          recordId: finding.id,
        );
        await _syncRepository.markRecordPending(
          entityType: 'diveSafetyFindings',
          recordId: finding.id,
          localUpdatedAt: finding.createdAt.millisecondsSinceEpoch,
        );
      }

      await _db
          .into(_db.diveSafetyReviews)
          .insertOnConflictUpdate(
            DiveSafetyReviewsCompanion.insert(
              diveId: review.diveId,
              engineVersion: review.engineVersion,
              reviewedAt: reviewedAtMs,
              inputsHash: Value(review.inputsHash),
            ),
          );
      // A profile change tombstones the marker (clearReviewForDive); the
      // recompute brings it back under the same key.
      await _syncRepository.removeDeletion(
        entityType: 'diveSafetyReviews',
        recordId: review.diveId,
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveSafetyReviews',
        recordId: review.diveId,
        localUpdatedAt: reviewedAtMs,
      );
      // No parent-dive bump: both safety tables export their pending rows on
      // their own (SyncDataSerializer.parentGatedChildEntities), and
      // re-stamping the dive for a child-only change lets this device's
      // stale dive row beat a peer's newer edit (#1769).
    });
    SyncEventBus.notifyLocalChange();
    return SafetyReview(
      diveId: review.diveId,
      engineVersion: review.engineVersion,
      reviewedAt: review.reviewedAt,
      inputsHash: review.inputsHash,
      findings: persisted,
    );
  });

  Future<void> setDismissed({
    required String findingId,
    required bool dismissed,
    required DateTime now,
  }) async {
    final nowMs = now.millisecondsSinceEpoch;
    await _db.transaction(() async {
      final finding = await (_db.select(
        _db.diveSafetyFindings,
      )..where((t) => t.id.equals(findingId))).getSingleOrNull();
      if (finding == null) return;
      await (_db.update(
        _db.diveSafetyFindings,
      )..where((t) => t.id.equals(findingId))).write(
        DiveSafetyFindingsCompanion(
          dismissedAt: Value(dismissed ? nowMs : null),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveSafetyFindings',
        recordId: findingId,
        localUpdatedAt: nowMs,
      );
      // dive_safety_findings has no HLC of its own; the incremental exporter
      // pulls findings for dives whose parent HLC advanced. A standalone
      // dismiss/restore never touches the dive, so bump the parent dive's HLC
      // here too or the change is stranded and never reaches other devices.
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: finding.diveId,
        localUpdatedAt: nowMs,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Chunk size for the `dive_id IN (...)` clause of a bulk dismiss. SQLite
  /// caps the number of bound variables per statement, and one transaction
  /// spanning a whole logbook would hold the write lock for the entire run.
  static const int dismissChunkSize = 200;

  /// Dismisses or restores every finding on [diveIds] whose rule is in
  /// [enabledRuleIds], returning how many findings actually changed.
  ///
  /// [enabledRuleIds] carries the rules the user has switched on, so a rule
  /// hidden in settings is never silently dismissed. It also excludes rows
  /// whose rule_id this build does not recognise (a newer app or sync payload):
  /// dismissing an observation we cannot render would hide it for good.
  ///
  /// Only rows whose dismissed state really flips are touched. An
  /// unconditional UPDATE would mark every listed dive pending, and the
  /// incremental exporter gates on `dives.hlc`, so a no-op tap would push the
  /// whole logbook.
  Future<int> setDismissedForDives({
    required List<String> diveIds,
    required bool dismissed,
    required Set<String> enabledRuleIds,
    required DateTime now,
    int chunkSize = dismissChunkSize,
  }) async {
    if (diveIds.isEmpty || enabledRuleIds.isEmpty) return 0;
    final nowMs = now.millisecondsSinceEpoch;
    final ruleIds = enabledRuleIds.toList();
    var changed = 0;

    try {
      for (var start = 0; start < diveIds.length; start += chunkSize) {
        final end = start + chunkSize;
        final chunk = diveIds.sublist(
          start,
          end < diveIds.length ? end : diveIds.length,
        );
        // Only dives with a current review: clearReviewForDive keeps an
        // invalidated review's findings for the recompute to diff against
        // (#1926), and nothing shows them until then.
        Expression<bool> pending($DiveSafetyFindingsTable t) =>
            t.diveId.isIn(chunk) &
            t.ruleId.isIn(ruleIds) &
            (dismissed ? t.dismissedAt.isNull() : t.dismissedAt.isNotNull()) &
            existsQuery(
              _db.selectOnly(_db.diveSafetyReviews)
                ..addColumns([_db.diveSafetyReviews.diveId])
                ..where(_db.diveSafetyReviews.diveId.equalsExp(t.diveId)),
            );

        await _db.transaction(() async {
          // Read the affected ids first: the UPDATE below cannot report which
          // rows it touched, and each one needs its own markRecordPending.
          final rows = await (_db.select(
            _db.diveSafetyFindings,
          )..where(pending)).get();
          if (rows.isEmpty) return;

          await (_db.update(_db.diveSafetyFindings)..where(pending)).write(
            DiveSafetyFindingsCompanion(
              dismissedAt: Value(dismissed ? nowMs : null),
              // Its own clock, beside the marks below (#2644).
              hlc: Value(await _syncRepository.issueRowClock()),
            ),
          );
          for (final row in rows) {
            await _syncRepository.markRecordPending(
              entityType: 'diveSafetyFindings',
              recordId: row.id,
              localUpdatedAt: nowMs,
            );
          }
          // Same parent-HLC rule as setDismissed: findings carry no HLC
          // of their own, so the incremental exporter only picks them up
          // for dives whose HLC advanced. Bump only the dives that
          // actually changed.
          for (final diveId in {for (final row in rows) row.diveId}) {
            await _syncRepository.markRecordPending(
              entityType: 'dives',
              recordId: diveId,
              localUpdatedAt: nowMs,
            );
          }
          changed += rows.length;
        });
      }
    } finally {
      // Each chunk is its own transaction, so a failure partway through
      // leaves the earlier ones committed and marked pending. Announce them
      // anyway or those records sit unsynced until an unrelated write happens
      // to kick the sync layer.
      if (changed > 0) SyncEventBus.notifyLocalChange();
    }
    return changed;
  }

  /// Invalidation hook for profile writes: drops the review marker so the
  /// next view recomputes against the new profile. The findings rows stay,
  /// so that recompute diffs against them and a re-import reaching the same
  /// findings mints no tombstones (#1926). Readers gate on the marker:
  /// [getReview] returns null without one, and the dive list's badge counts
  /// findings only on dives that have one. Static so both dive repositories
  /// can call it without holding a SafetyFindingsRepository.
  static Future<void> clearReviewForDive(
    AppDatabase db,
    SyncRepository sync,
    String diveId,
  ) async {
    final deletedMarker = await (db.delete(
      db.diveSafetyReviews,
    )..where((t) => t.diveId.equals(diveId))).go();
    if (deletedMarker > 0) {
      await sync.logDeletion(entityType: 'diveSafetyReviews', recordId: diveId);
    }
  }

  /// Maps a stored finding row to its domain entity, or null when the row's
  /// rule_id does not correspond to a known [SafetyRuleId]. Callers drop null
  /// rows rather than surface a coerced (misleading) rule.
  SafetyFinding? _toDomain(DiveSafetyFinding row) {
    final ruleId = SafetyRuleId.fromDbValue(row.ruleId);
    if (ruleId == null) return null;
    return SafetyFinding(
      id: row.id,
      diveId: row.diveId,
      ruleId: ruleId,
      severity: SafetySeverity.fromDbValue(row.severity),
      startTimestamp: row.startTimestamp,
      endTimestamp: row.endTimestamp,
      value: row.value,
      engineVersion: row.engineVersion,
      dismissedAt: row.dismissedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.dismissedAt!),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    );
  }
}
