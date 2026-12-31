import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/features/dive_energy/data/services/dive_energy_fold.dart';
import 'package:submersion/features/dive_log/data/repositories/fill_card_links.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_dive_relink.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/data/services/data_source_strand.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_credits.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_findings.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_trip_costs.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_links.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/services/merged_media_time_offset.dart';
import 'package:submersion/features/dive_log/domain/services/unreadable_series_exception.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart'
    as series;
import 'package:submersion/features/dive_log/domain/services/annotation_links.dart';
import 'package:submersion/features/dive_log/domain/services/dive_merge_builder.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';

/// Result of a successful merge: the new dive plus the pre-merge snapshot
/// needed to undo it.
class DiveMergeOutcome {
  const DiveMergeOutcome({required this.mergedDive, required this.snapshot});
  final domain.Dive mergedDive;
  final DiveMergeSnapshot snapshot;
}

/// Applies and undoes sequential dive combines (#449).
/// Mirrors the BulkDiveEditService shape: snapshot -> one transaction ->
/// one SyncEventBus notify.
class DiveMergeService {
  DiveMergeService(this._diveRepo);

  final DiveRepository _diveRepo;

  final _uuid = const Uuid();
  final _builder = const DiveMergeBuilder();
  final _sync = SyncRepository();
  final _roleLinks = DiveRoleLinkRepository();
  final _tagRepository = TagRepository();
  final _profileSeries = ProfileSeriesRepository();
  final _tankSeries = TankPressureSeriesRepository();
  final _navTracks = NavTrackRepository();
  final _foldLinks = DiveFoldLinks();
  final _scenarios = DiveScenarioFold();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Reads (does not mutate) every row belonging to [diveIds] so a merge
  /// can later be applied and, if needed, undone.
  Future<DiveMergeSnapshot> captureSnapshot(
    List<String> diveIds,
    String mergedDiveId, {
    Map<String, int> foldedDives = const {},
  }) async {
    return DiveMergeSnapshot.capture(
      _db,
      diveIds,
      mergedDiveId,
      foldedDives: foldedDives,
    );
  }

  /// Returns the first non-null [pick] value in chronological order, or
  /// null if none of [orderedRows] has one.
  T? _firstNonNullDiveColumn<T>(
    List<Dive> orderedRows,
    T? Function(Dive) pick,
  ) {
    for (final row in orderedRows) {
      final value = pick(row);
      if (value != null) return value;
    }
    return null;
  }

  T? _lastNonNullDiveColumn<T>(
    List<Dive> orderedRows,
    T? Function(Dive) pick,
  ) => _firstNonNullDiveColumn(orderedRows.reversed.toList(), pick);

  /// The sum of every segment's value, or null when none has one: a dose
  /// such as OTU accumulates over the whole combined dive (issue #4136).
  double? _summedDiveColumn(
    List<Dive> orderedRows,
    double? Function(Dive) pick,
  ) {
    final values = orderedRows.map(pick).nonNulls;
    return values.isEmpty ? null : values.reduce((a, b) => a + b);
  }

  /// The rows whose exposure was measured: the logged segments, so a plan's
  /// computed CNS or OTU never lands on the logged dive (issue #3924), as
  /// `DiveMergeBuilder` keeps a plan's values out of its summaries. Every
  /// row when all of them are plans.
  List<Dive> _loggedDiveRows(List<Dive> orderedRows) {
    final logged = orderedRows.where((r) => !r.isPlanned).toList();
    return logged.isEmpty ? orderedRows : logged;
  }

  /// The draft that hosts a gap's surface samples: the segment's primary
  /// series, else one with a computer, else its first series.
  _SeriesDraft? _adjacentDraft(List<_SeriesDraft> drafts, String diveId) {
    final segment = drafts.where((d) => d.diveId == diveId).toList();
    if (segment.isEmpty) return null;
    for (final d in segment) {
      if (d.isPrimary) return d;
    }
    for (final d in segment) {
      if (d.computerId != null) return d;
    }
    return segment.first;
  }

  /// Median inter-sample delta of the previous segment (then the next, then
  /// 60 s), over every series of that segment.
  int _nativeSampleIntervalSecondsOf(
    List<series.ProfileSeries> originals,
    MergeGap gap,
  ) {
    for (final diveId in [gap.afterDiveId, gap.beforeDiveId]) {
      final timestamps = [
        for (final s in originals)
          if (s.diveId == diveId)
            for (final p in s.samples) p.timestamp,
      ]..sort();
      final deltas = <int>[
        for (var i = 1; i < timestamps.length; i++)
          if (timestamps[i] - timestamps[i - 1] > 0)
            timestamps[i] - timestamps[i - 1],
      ];
      if (deltas.isNotEmpty) {
        deltas.sort();
        return deltas[deltas.length ~/ 2];
      }
    }
    return 60;
  }

  /// Merges [diveIds] into one new dive inside a single transaction.
  ///
  /// Throws [ArgumentError] (via [DiveMergeBuilder.build]) if the selection
  /// is not a valid sequential combine (too few dives, mixed divers, or
  /// overlapping timelines) -- nothing is read from the DB via a snapshot
  /// and nothing is written in that case.
  Future<DiveMergeOutcome> apply(List<String> diveIds) => _applyInner(diveIds);

  /// Runs [body] in one transaction filed under one change log entry
  /// labelled [label]. The log's context is database-wide, so the entry is
  /// opened and closed inside the transaction, as a re-parse's is: no other
  /// writer, such as a sync apply, can be filed under it, nor it under
  /// theirs.
  Future<void> _inEntry(String label, Future<void> Function() body) =>
      _db.transaction(() => ChangeLogScope.bulk(_db, label: label, body: body));

  Future<DiveMergeOutcome> _applyInner(List<String> diveIds) async {
    // Every series this operation will carry across has to decode: it
    // re-bases the samples onto the merged timeline and then deletes the
    // dives that hold them, and reads answer an unreadable blob with null,
    // so one would be dropped on the way through and then deleted with its
    // dive. Checked before anything is written.
    final unreadable = [
      ...await _profileSeries.unreadableSeriesIds(diveIds),
      ...await _tankSeries.unreadableSeriesIds(diveIds),
    ];
    if (unreadable.isNotEmpty) throw UnreadableSeriesException(unreadable);

    final sources = await _diveRepo.getDivesByIds(diveIds);
    final tagsByDive = await _tagRepository.getTagsForDives(diveIds);

    // Sightings from rows (speciesName not needed for persistence).
    final sightingRows = await (_db.select(
      _db.sightings,
    )..where((t) => t.diveId.isIn(diveIds))).get();
    final sightingsByDive = <String, List<domain.MarineSighting>>{};
    for (final row in sightingRows) {
      sightingsByDive
          .putIfAbsent(row.diveId, () => [])
          .add(
            domain.MarineSighting(
              id: row.id,
              speciesId: row.speciesId,
              speciesName: '',
              abundance: SightingAbundance.fromStorage(row.abundance),
              count: row.count,
              notes: row.notes,
              seenAtSeconds: row.seenAtSeconds,
            ),
          );
    }

    // Throws ArgumentError for non-sequential selections; nothing has been
    // written yet, so the DB is untouched on failure.
    final result = _builder.build(
      sources,
      tagsByDive: tagsByDive,
      sightingsByDive: sightingsByDive,
      idGenerator: _uuid.v4,
    );
    final mergedId = result.mergedDive.id;
    // Each segment, earliest first as the credits move, by its offset on
    // the merged timeline.
    final snapshot = await captureSnapshot(
      diveIds,
      mergedId,
      foldedDives: {
        for (final d in result.sortedSources)
          d.id: result.segmentOffsetsSeconds[d.id] ?? 0,
      },
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    // The events come across under fresh ids (step 5), and an annotation is
    // held together by its id, so the links in the combined Notes follow
    // them (#4109).
    final mergedEventIds = {
      for (final row in snapshot.eventRows) row.id: _uuid.v4(),
    };
    final mergedDive = result.mergedDive.copyWith(
      notes: renameAnnotationLinks(result.mergedDive.notes, mergedEventIds),
    );

    await _inEntry(ChangeLogLabels.merge, () async {
      // 1. Merged dive + entity-carried children (tanks, weights, custom
      //    fields, profile=[], equipment, tags, dive types).
      await _diveRepo.createDive(mergedDive);
      await restoreFillCardLinks(_db, _sync, mergedDive.tanks, now: now);

      // 1b. Columns the domain Dive entity has no field for (computerId,
      //     importVersion, cnsStart/cnsEnd/otu) never travel through
      //     createDive's round-trip through the domain layer, so backfill
      //     them directly from the source rows here, chronologically
      //     (sortedSources order). An identity column takes the first
      //     non-null value; a whole-dive one (CNS at the end, the OTU dose)
      //     takes the last segment's or the sum (issue #4136). Same
      //     transaction/record as createDive's write above, so no separate
      //     markRecordPending is needed.
      final chronologicalDiveRows = [
        for (final source in result.sortedSources)
          snapshot.diveRows.firstWhere((r) => r.id == source.id),
      ];
      await (_db.update(_db.dives)..where((t) => t.id.equals(mergedId))).write(
        DivesCompanion(
          computerId: Value(
            _firstNonNullDiveColumn(chronologicalDiveRows, (r) => r.computerId),
          ),
          importVersion: Value(
            _firstNonNullDiveColumn(
              chronologicalDiveRows,
              (r) => r.importVersion,
            ),
          ),
          // cnsStart is NOT NULL (default 0), so the earliest source's value
          // is always the "first non-null" one.
          cnsStart: Value(chronologicalDiveRows.first.cnsStart),
          // Every segment's media moves here in step 12, and the combined
          // dive holds one shift for all of it (issue #4539).
          mediaTimeOffsetSeconds: Value(
            mergedMediaTimeOffsetSeconds(
              [
                for (final row in chronologicalDiveRows)
                  (diveId: row.id, offsetSeconds: row.mediaTimeOffsetSeconds),
              ],
              diveIdsWithMedia: {
                for (final dives in snapshot.mediaDiveIds.values) ...dives,
              },
            ),
          ),
          cnsEnd: Value(
            _lastNonNullDiveColumn(
              _loggedDiveRows(chronologicalDiveRows),
              (r) => r.cnsEnd,
            ),
          ),
          otu: Value(
            _summedDiveColumn(
              _loggedDiveRows(chronologicalDiveRows),
              (r) => r.otu,
            ),
          ),
        ),
      );

      // Owning-source ids for the merged dive (issue #1149). The source
      // rows themselves are not inserted until step 10, but the profile
      // copy below has to reference them, so mint the ids up front and let
      // step 10 reuse them. A profile row whose sourceId names no copied row
      // falls back to its own segment's source, so samples never end up
      // pointing at a row on a dive this merge is about to consume.
      final mergedSourceIds = <String, String>{
        for (final row in snapshot.dataSourceRows) row.id: _uuid.v4(),
      };
      // Every segment's removed-cylinder record, unioned as sync and split
      // carry it (issue #5520): createDive writes none, and without it a
      // resync of the combined dive, or of a half uncombined from it, adds
      // back a cylinder the diver removed.
      final removedCylinders = combinedRemovedCylinders([
        for (final row in chronologicalDiveRows)
          (record: row.removedCylinders, computerId: row.computerId),
      ], mergedSourceIds);
      if (removedCylinders != null) {
        await (_db.update(_db.dives)..where((t) => t.id.equals(mergedId)))
            .write(DivesCompanion(removedCylinders: Value(removedCylinders)));
      }
      // Inserted here rather than at their step-10 slot: a profile series
      // row's sourceId is a real FK and foreign_keys is ON, so the parent
      // rows must land before the samples that reference them.
      //
      // Carried as provenance; NEVER primary (a merged profile is
      // user-authored -- reparse must not rewrite it).
      //     isPrimary false only stops reparse from rewriting the dives row
      //     and tanks. The profile is kept by sourceOwnsProfileStrand: a
      //     dive with no primary row (#1164), or a row carrying the
      //     mergeSourceSlot stamped below (#4367), does not own its strand,
      //     since these samples are re-based with no offset recorded.
      // DiveRepository.saveComputerReading does not call
      // markRecordPending for diveDataSources rows either -- it relies on
      // the parent dive's pending record (step 1) to carry the change, so
      // no per-row markRecordPending here mirrors that.
      //
      // EVERY row is carried, including several sharing one computerId --
      // the shape a same-computer split-pair merge produces. Do NOT collapse
      // them here (#1045): rows that share a computerId are not duplicates.
      // Each is the sole surviving copy of one download's rawData,
      // rawFingerprint and sourceUuid once step 13 deletes the originals, and
      // all three are load-bearing:
      //   - getSourceKeysByDiveId unions source_uuid/raw_fingerprint across
      //     ALL of a dive's rows so a re-download of EITHER half resolves as
      //     a duplicate; dropping a row makes that half import as a new dive.
      //   - ReparseService.getSourcesForDiveReparse selects on rawData, so a
      //     dropped row's bytes can never be re-parsed by a later
      //     libdivecomputer.
      // The duplicate is a display-side concern only, and is canonicalized on
      // read by _canonicalDataSourceRows (#1005). The gap that comment
      // described came from the old row-per-sample dive_profiles table, which
      // attributed samples by computerId alone; computerId was then treated
      // as a per-dive unique source key the schema never guaranteed. A profile
      // series row's sourceId closes that gap (#1149): each carried row keeps
      // its own id here and the copied samples point at it, so the strands
      // stay separable without a lossy write.

      // Each carried row's slot among its OWN segment's STRANDS (#1451).
      // Read-side canonicalization collapses rows sharing a slot into one
      // display source, so the two halves of one physical dive stop being
      // offered as switchable alternatives -- the state that made the chart
      // draw only the active half. Strands are ordered like every canonical
      // read (primary first, then oldest), so a consolidated segment's
      // primary computer always takes slot 0 and its folded-in computer slot
      // 1, and the two segments' strands line up rather than crossing over.
      //
      // Numbered per strand rather than per row, because a segment can arrive
      // already collapsed: combining A+B and then combining that result with
      // C hands this pass a segment whose two rows deliberately share a slot.
      // Indexing rows would split them to 0 and 1 while C took 0 again, so
      // the dive would show two chips whose spans interleave -- #1451 again,
      // one combine later, with the middle segment hidden behind a chip.
      //
      // Overwrites whatever slot a row already carried: the incoming slot
      // names a strand within the OLD dive, and only its grouping survives.
      final rowsBySegment = <String, List<DiveDataSourcesData>>{};
      for (final row in snapshot.dataSourceRows) {
        (rowsBySegment[row.diveId] ??= <DiveDataSourcesData>[]).add(row);
      }
      final mergeSlotByRowId = <String, int>{};
      for (final rows in rowsBySegment.values) {
        rows.sort(compareDataSourcesInShownOrder);
        final strandOf = dataSourceStrandKeysById(rows);
        final slotByStrand = <String, int>{};
        for (final row in rows) {
          mergeSlotByRowId[row.id] = slotByStrand[strandOf[row.id]!] ??=
              slotByStrand.length;
        }
      }
      for (final row in snapshot.dataSourceRows) {
        await _db
            .into(_db.diveDataSources)
            .insert(
              row
                  .toCompanion(false)
                  .copyWith(
                    id: Value(mergedSourceIds[row.id]!),
                    diveId: Value(mergedId),
                    isPrimary: const Value(false),
                    mergeSourceSlot: Value(mergeSlotByRowId[row.id]),
                  ),
            );
      }

      // Reuses the grouping above, so the fallback owner is picked from a
      // segment already in canonical order: with no primary row it lands on
      // the oldest rather than on whatever order the snapshot query returned.
      String? mergedSourceIdFor(String diveId, String? sourceId) {
        final mapped = mergedSourceIds[sourceId];
        if (mapped != null) return mapped;
        final segment = rowsBySegment[diveId];
        if (segment == null || segment.isEmpty) return null;
        final owner = segment.firstWhere(
          (r) => r.isPrimary,
          orElse: () => segment.first,
        );
        return mergedSourceIds[owner.id];
      }

      // 1b2. The diver's hand-set values the combined dive took keep their
      //      marks; a value the merge recomputed does not (issue #4909).
      await carryHandSetMarks(_db, mergedId, snapshot.diveRows);
      // And each merged cylinder's, from the cylinders folded into it: a
      // fold keeps the first half's start and the last half's end (issue
      // #5057).
      final cylinderSources = <String, List<DiveTank>>{};
      for (final row in snapshot.tankRows) {
        final merged = result.tankIdMap[row.id];
        if (merged != null) (cylinderSources[merged] ??= []).add(row);
      }
      await carryCylinderHandSetMarks(
        _db,
        cylinderSources,
        issueRowClock: _sync.issueRowClock,
      );

      // 1c. Each merged tank's source (v251, issue #2716): the source of the
      //     earliest original tank folded into it, re-pointed like the
      //     series below. Read live, before step 13 deletes the originals;
      //     createDive above never writes the column.
      final originalTankSources = <String, String>{
        for (final id in diveIds) ...await resolveTankSources(_db, id),
      };
      final mergedTankSources = <String, String?>{};
      for (final source in result.sortedSources) {
        final originals =
            snapshot.tankRows.where((t) => t.diveId == source.id).toList()
              ..sort((a, b) => a.tankOrder.compareTo(b.tankOrder));
        for (final t in originals) {
          final merged = result.tankIdMap[t.id];
          if (merged == null || mergedTankSources.containsKey(merged)) {
            continue;
          }
          mergedTankSources[merged] = mergedSourceIdFor(
            t.diveId,
            originalTankSources[t.id],
          );
        }
      }
      for (final MapEntry(key: tankId, value: sourceId)
          in mergedTankSources.entries) {
        if (sourceId == null) continue;
        await (_db.update(_db.diveTanks)..where((t) => t.id.equals(tankId)))
            .write(DiveTanksCompanion(sourceId: Value(sourceId)));
        await _sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: tankId,
          localUpdatedAt: now,
        );
      }

      // 2. Profile series re-based onto the merged timeline (preserves
      //    computerId/isPrimary/samples), one draft per original series.
      //    Read live, before anything is deleted (step 13 removes the
      //    sources).
      final seriesByDive = await _profileSeries.getSeriesForDives(diveIds);
      final originals = [
        for (final id in diveIds)
          ...(seriesByDive[id] ?? const <series.ProfileSeries>[]),
      ];
      final drafts = <_SeriesDraft>[
        for (final s in originals)
          _SeriesDraft(
            diveId: s.diveId,
            computerId: s.computerId,
            sourceId: s.sourceId,
            isPrimary: s.isPrimary,
            activatedAt: Value(s.activatedAt),
            isEdit: s.isEdit,
            samples: [
              for (final p in s.samples)
                p.shiftedBy(result.segmentOffsetsSeconds[s.diveId] ?? 0),
            ],
          ),
      ];
      // 3. Synthesized 0-depth samples across each gap (skip tiny gaps), at
      //    the source profile's native cadence and hugging both boundaries:
      //    a 2-point fill leaves a sample hole that the chart's curve
      //    smoothing draws as a swooping line with an overshoot loop (#449
      //    manual test). Appended to the adjacent segment's hosting draft so
      //    getProfilesBySource (dive_repository_impl.dart) doesn't see a
      //    bogus extra 'original' source next to the real computer's rows.
      for (final gap in result.gaps) {
        if (gap.endSeconds - gap.startSeconds < 2) continue;
        final host =
            _adjacentDraft(drafts, gap.afterDiveId) ??
            _adjacentDraft(drafts, gap.beforeDiveId);
        final interval = _nativeSampleIntervalSecondsOf(originals, gap);
        // Cap the fill so a very long surface interval (hours/days) at a
        // dense cadence can't generate tens of thousands of rows in one
        // transaction; a few hundred flat points render identically.
        final minStep = ((gap.endSeconds - gap.startSeconds) / 300).ceil();
        final step = interval > minStep ? interval : minStep;
        final timestamps = <int>[
          for (var ts = gap.startSeconds + 1; ts < gap.endSeconds; ts += step)
            ts,
        ];
        if (timestamps.last != gap.endSeconds - 1) {
          timestamps.add(gap.endSeconds - 1);
        }
        final surface = [
          for (final ts in timestamps) ProfileSample(timestamp: ts, depth: 0),
        ];
        if (host != null) {
          host.samples.addAll(surface);
        } else {
          // No profile on either side: mirrors what a dive_profiles row
          // carried when unattributed, a null computer, a null source and
          // is_primary true; today's series row keeps the same convention.
          drafts.add(
            _SeriesDraft(
              diveId: gap.afterDiveId,
              computerId: null,
              sourceId: null,
              isPrimary: true,
              // Live with no source, the shape that reads as an edit over
              // anything demoted beneath, so it says it is none (#4386).
              isEdit: false,
              samples: surface,
              synthetic: true,
            ),
          );
        }
      }
      for (final d in drafts) {
        if (d.samples.isEmpty) continue;
        await _profileSeries.insertSeries(
          diveId: mergedId,
          computerId: d.computerId,
          sourceId: d.synthetic
              ? null
              : mergedSourceIdFor(d.diveId, d.sourceId),
          isPrimary: d.isPrimary,
          activatedAt: d.activatedAt,
          isEdit: d.isEdit,
          samples: d.samples,
          now: now,
        );
      }

      // 4. Surface events at each gap boundary (skip tiny gaps -- same
      //    threshold as step 3's synthesized samples).
      for (final gap in result.gaps) {
        if (gap.endSeconds - gap.startSeconds < 2) continue;
        for (final ts in [gap.startSeconds, gap.endSeconds]) {
          final eventId = _uuid.v4();
          await _db
              .into(_db.diveProfileEvents)
              .insert(
                DiveProfileEventsCompanion.insert(
                  id: eventId,
                  diveId: mergedId,
                  timestamp: ts,
                  eventType: 'surface',
                  severity: const Value('info'),
                  depth: const Value(0),
                  source: const Value('app'),
                  createdAt: now,
                ),
              );
          await _sync.markRecordPending(
            entityType: 'diveProfileEvents',
            recordId: eventId,
            localUpdatedAt: now,
          );
        }
      }

      // 5. Existing profile events, re-based, tank text-refs remapped.
      for (final row in snapshot.eventRows) {
        final offset = result.segmentOffsetsSeconds[row.diveId] ?? 0;
        final eventId = mergedEventIds[row.id]!;
        await _db
            .into(_db.diveProfileEvents)
            .insert(
              row
                  .toCompanion(false)
                  .copyWith(
                    id: Value(eventId),
                    diveId: Value(mergedId),
                    timestamp: Value(row.timestamp + offset),
                    tankId: Value(
                      row.tankId == null
                          ? null
                          : result.tankIdMap[row.tankId] ?? row.tankId,
                    ),
                  ),
            );
        await _sync.markRecordPending(
          entityType: 'diveProfileEvents',
          recordId: eventId,
          localUpdatedAt: now,
        );
      }

      // 6. Gas switches, re-based + tank FK remapped (drop unmappable).
      for (final row in snapshot.gasSwitchRows) {
        final newTankId = result.tankIdMap[row.tankId];
        if (newTankId == null) continue;
        final offset = result.segmentOffsetsSeconds[row.diveId] ?? 0;
        final switchId = _uuid.v4();
        await _db
            .into(_db.gasSwitches)
            .insert(
              row
                  .toCompanion(false)
                  .copyWith(
                    id: Value(switchId),
                    diveId: Value(mergedId),
                    tankId: Value(newTankId),
                    timestamp: Value(row.timestamp + offset),
                  ),
            );
        await _sync.markRecordPending(
          entityType: 'gasSwitches',
          recordId: switchId,
          localUpdatedAt: now,
        );
      }

      // 7. Tank pressure series, re-based + remapped onto the merged tanks.
      //    Each series insert is marked pending and stamped with an hlc by
      //    the repository, same as createDive's profile series.
      for (final id in diveIds) {
        for (final s in await _tankSeries.getSeriesForDive(id)) {
          final newTankId = result.tankIdMap[s.tankId];
          if (newTankId == null || s.samples.isEmpty) continue;
          final offset = result.segmentOffsetsSeconds[s.diveId] ?? 0;
          // The owning source follows the series (issue #2440). An
          // unattributed series of a segment with several sources is left
          // unattributed rather than handed to one of them: nothing says
          // which recorded it. A source that is none of the merged ones tells
          // no more than no source at all, as in consolidation.
          final knownSource =
              s.sourceId != null && mergedSourceIds.containsKey(s.sourceId);
          final ambiguous =
              !knownSource && (rowsBySegment[s.diveId]?.length ?? 0) > 1;
          await _tankSeries.insertSeries(
            diveId: mergedId,
            tankId: newTankId,
            computerId: s.computerId,
            sourceId: ambiguous
                ? null
                : mergedSourceIdFor(s.diveId, s.sourceId),
            samples: [for (final p in s.samples) p.shiftedBy(offset)],
            now: now,
          );
        }
      }

      // 8. Buddies: union by buddyId, chronological (sortedSources order).
      final seenBuddies = <String>{};
      for (final source in result.sortedSources) {
        for (final row in snapshot.buddyRows.where(
          (r) => r.diveId == source.id,
        )) {
          if (!seenBuddies.add(row.buddyId)) continue;
          final buddyRowId = _uuid.v4();
          await _db
              .into(_db.diveBuddies)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(buddyRowId),
                      diveId: Value(mergedId),
                      createdAt: Value(now),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'diveBuddies',
            recordId: buddyRowId,
            localUpdatedAt: now,
          );
        }
      }
      // Each person's roles are the union of what they held on every source
      // (issue #1221); the copied rows above carry only the first primary.
      final sourceRoles = snapshot.resolvedBuddyRoles();
      for (final buddyId in seenBuddies) {
        await _roleLinks.writeBuddyRoles(
          mergedId,
          buddyId,
          DiveRoleSet.union([
            for (final source in result.sortedSources)
              ?sourceRoles[(source.id, buddyId)],
          ]),
          now: now,
        );
      }

      // 9. Merged sightings (already unioned by the builder).
      for (final s in result.mergedSightings) {
        await _db
            .into(_db.sightings)
            .insert(
              SightingsCompanion.insert(
                id: s.id,
                diveId: mergedId,
                speciesId: s.speciesId,
                abundance: Value(s.abundance.storageValue),
                count: Value(s.count),
                notes: Value(s.notes),
                seenAtSeconds: Value(s.seenAtSeconds),
              ),
            );
        await _sync.markRecordPending(
          entityType: 'sightings',
          recordId: s.id,
          localUpdatedAt: now,
        );
      }

      // 10. Data sources are inserted ahead of step 2 -- see the note there.

      // 11. Tide record: first dive's only.
      final firstTide = snapshot.tideRows
          .where((r) => r.diveId == result.sortedSources.first.id)
          .toList();
      if (firstTide.isNotEmpty) {
        final tideId = _uuid.v4();
        await _db
            .into(_db.tideRecords)
            .insert(
              firstTide.first
                  .toCompanion(false)
                  .copyWith(id: Value(tideId), diveId: Value(mergedId)),
            );
        await _sync.markRecordPending(
          entityType: 'tideRecords',
          recordId: tideId,
          localUpdatedAt: now,
        );
      }

      // 11b. Apple Health readings (issue #637): the first dive's that has
      // any, so a watch dive merged after a downloaded one keeps its own.
      final sourceOrder = [for (final d in result.sortedSources) d.id];
      final health = [...snapshot.healthRows]
        ..sort(
          (a, b) => sourceOrder
              .indexOf(a.diveId)
              .compareTo(sourceOrder.indexOf(b.diveId)),
        );
      if (health.isNotEmpty) {
        final healthId = _uuid.v4();
        await _db
            .into(_db.diveHealthRecords)
            .insert(
              health.first
                  .toCompanion(false)
                  .copyWith(
                    id: Value(healthId),
                    diveId: Value(mergedId),
                    updatedAt: Value(now),
                  ),
            );
        await _sync.markRecordPending(
          entityType: 'diveHealthRecords',
          recordId: healthId,
          localUpdatedAt: now,
        );
      }

      // 11c. Active energy: the segments' sum. Device-local, so nothing is
      // marked for sync.
      await DiveEnergyFold(_db).carry(
        rows: snapshot.energyRows,
        segmentIds: sourceOrder,
        toDiveId: mergedId,
        now: now,
      );

      // 12. Move the media links BEFORE deleting sources (they cascade).
      await moveMediaDiveLinks(_db, _sync, snapshot.mediaDiveIds, mergedId);
      // Their species tags follow the sightings step 9 carried across under
      // new ids, before the old ones' delete clears the link.
      await relinkSightingTags(
        _db,
        _sync,
        fromSightingIds: [for (final r in snapshot.sightingRows) r.id],
        toDiveId: mergedId,
        now: now,
      );

      // 12b. Documents follow the media to the merged dive (issue #2613).
      await DocumentRepository().reassignOwner(
        DocumentOwnerKind.dive,
        diveIds,
        mergedId,
      );

      // 12c. So do measured routes and whatever else points at the sources
      // (issue #3918).
      await _navTracks.moveLinks(fromDiveIds: diveIds, toDiveId: mergedId);
      await _foldLinks.move(fromDiveIds: diveIds, toDiveId: mergedId, now: now);
      // Course requirement credits (the earliest segment's per course) and
      // plan links, which the delete would cascade or clear.
      await DiveFoldCredits(_db, _sync).move(
        fromDiveIds: [for (final d in result.sortedSources) d.id],
        toDiveId: mergedId,
        now: now,
      );
      // The trip cost line of the earliest segment on one, a line that counts
      // the merged dive going first (issue #5959).
      await DiveFoldTripCosts(_db, _sync).move(
        fromDiveIds: [for (final d in result.sortedSources) d.id],
        toDiveId: mergedId,
        now: now,
      );
      // 12d. Dive Lab scenarios, which the delete below would cascade away,
      // along the merged timeline as the sightings are.
      await _scenarios.move(
        offsets: {
          for (final id in diveIds) id: result.segmentOffsetsSeconds[id] ?? 0,
        },
        toDiveId: mergedId,
        now: now,
      );

      // 13. Delete sources through the tombstone-logging path.
      await _diveRepo.bulkDeleteDives(diveIds);
    });

    SyncEventBus.notifyLocalChange();
    return DiveMergeOutcome(mergedDive: mergedDive, snapshot: snapshot);
  }

  /// Restores the source dives exactly and removes the merged dive.
  Future<void> undo(DiveMergeSnapshot snapshot) => _undoInner(snapshot);

  Future<void> _undoInner(DiveMergeSnapshot snapshot) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    await _inEntry(ChangeLogLabels.undoMerge, () async {
      // Remove the merged dive's own children explicitly, then the dive row
      // itself (tombstone logged so the merge's remote copies are deleted
      // too). Child tables declare ON DELETE CASCADE, but that only fires
      // when the connection has `PRAGMA foreign_keys = ON`; deleting
      // explicitly keeps undo correct even where it is off, and avoids
      // leaving orphaned merge-output rows for the verbatim re-inserts below
      // to collide with.
      final mergedId = snapshot.mergedDiveId;
      // The scenarios the merge moved, as they stand now: deleting the
      // merged dive below cascades them away.
      final scenariosNow = await _scenarios.read([mergedId]);
      // Its credits and the captured species tags as they stand too, so
      // what the diver changed since the fold is told from what the fold
      // left, and kept.
      final creditsNow = await DiveFoldCredits(
        _db,
        _sync,
      ).readCredits([mergedId]);
      final costLinksNow = await DiveFoldTripCosts(
        _db,
        _sync,
      ).readLinks([mergedId]);
      final tagsNow = await readSightingTagsBeforeUndo(
        _db,
        snapshot.speciesTagRows,
        keptDiveId: mergedId,
      );
      // Its findings too, whose dismissals the diver may have changed.
      final findingsNow = await DiveFoldFindings.read(_db, [mergedId]);
      // Series are tombstoned through the repository (row-level sync), not
      // the raw batch below: a cascade delete from deleteDive further down
      // would remove them without logging a deletion, and the merge's
      // series would never leave the other peers.
      await _profileSeries.deleteForDive(mergedId);
      await _tankSeries.deleteForDive(mergedId);
      // The merge's role rows (#1221): tombstoned and removed so a peer
      // drops them too.
      await _roleLinks.restoreRows(
        diveIds: [mergedId],
        diverRows: const [],
        buddyRows: const [],
      );
      await _db.batch((batch) {
        batch.deleteWhere(_db.diveTanks, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveWeights, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveCustomFields,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.diveEquipment, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveDiveTypes, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveCourses, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveTags, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveBuddies, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.sightings, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveProfileEvents,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.gasSwitches, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveDataSources,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.tideRecords, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveHealthRecords,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(
          _db.diveEnergyRecords,
          (t) => t.diveId.equals(mergedId),
        );
      });
      // cascadeMedia: false - this undo re-points the merged dive's media
      // back to the restored sources below; the cascade would delete (and
      // tombstone) those rows before the restore could reach them.
      await _diveRepo.deleteDive(mergedId, cascadeMedia: false);

      // Re-insert dives with ORIGINAL ids; newer HLC beats the tombstones.
      //
      // insertOrReplace (not a plain insert) throughout this method: child
      // tables use ON DELETE CASCADE, which only fires when the DB
      // connection has `PRAGMA foreign_keys = ON` (always true in the
      // running app; some test harnesses disable it). Falling back to plain
      // insert would then collide with rows deleteDive's cascade never
      // actually removed.
      for (final row in snapshot.diveRows) {
        await _db
            .into(_db.dives)
            .insert(
              row.toCompanion(false).copyWith(updatedAt: Value(now)),
              mode: InsertMode.insertOrReplace,
            );
        await _sync.markRecordPending(
          entityType: 'dives',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }

      // Data sources BEFORE the tanks: diveTanks.sourceId is an FK into
      // diveDataSources (v251, issue #2716), enforced immediately like the
      // tank FKs below. Sources reference no tank, so they can come first.
      await _db.batch((batch) {
        for (final r in snapshot.dataSourceRows) {
          batch.insert(
            _db.diveDataSources,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
      });

      // Tanks BEFORE the batch below: tank_pressure_series.tankId (and
      // gasSwitches.tankId further down) are FKs into diveTanks, and FK
      // enforcement is immediate under `PRAGMA foreign_keys = ON`, so the
      // parent tank rows must exist before any row that references them.
      for (final r in await withLiveFillCards(_db, snapshot.tankRows)) {
        await _db
            .into(_db.diveTanks)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }

      // Child rows verbatim (original ids never collide with merge output:
      // merged children all had fresh ids).
      await _db.batch((batch) {
        for (final r in snapshot.tideRows) {
          batch.insert(
            _db.tideRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.healthRows) {
          batch.insert(
            _db.diveHealthRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.energyRows) {
          batch.insert(
            _db.diveEnergyRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.equipmentRows) {
          batch.insert(
            _db.diveEquipment,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
      // Marked pending like every other restored child, for a fresh clock:
      // the verbatim rows carry their pre-operation clocks, which a peer
      // holding a newer copy refuses as stale (#2670).
      for (final (entityType, recordId) in snapshot.batchRestoredChildKeys) {
        await _sync.markRecordPending(
          entityType: entityType,
          recordId: recordId,
          localUpdatedAt: now,
        );
      }
      // Series restored after the batch above: dataSourceRows and diveTanks
      // (both inserted before it) are the series' FK parents and must be
      // back first.
      for (final r in snapshot.profileSeriesRows) {
        await _profileSeries.restoreSeriesRow(r, now: now);
      }
      for (final r in snapshot.tankSeriesRows) {
        await _tankSeries.restoreSeriesRow(r, now: now);
      }
      await _profileSeries.restoreRevisions(snapshot.profileRevisions);
      for (final r in snapshot.weightRows) {
        await _db
            .into(_db.diveWeights)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveWeights',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.customFieldRows) {
        await _db
            .into(_db.diveCustomFields)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveCustomFields',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.diveTypeRows) {
        await _db
            .into(_db.diveDiveTypes)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveDiveTypes',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.diveCourseRows) {
        await _db
            .into(_db.diveCourses)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveCourses',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.tagRows) {
        await _db
            .into(_db.diveTags)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveTags',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.buddyRows) {
        await _db
            .into(_db.diveBuddies)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveBuddies',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      await _roleLinks.restoreRows(
        diveIds: [for (final d in snapshot.diveRows) d.id],
        diverRows: snapshot.diverRoleRows,
        buddyRows: snapshot.buddyRoleRows,
      );
      for (final r in snapshot.sightingRows) {
        await _db
            .into(_db.sightings)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'sightings',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.eventRows) {
        await _db
            .into(_db.diveProfileEvents)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveProfileEvents',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.gasSwitchRows) {
        await _db
            .into(_db.gasSwitches)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'gasSwitches',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }

      // File the documents under their restored source dives (#2613).
      await DocumentRepository().restoreOwners(
        DocumentOwnerKind.dive,
        snapshot.documentDiveIds,
        movedTo: snapshot.mergedDiveId,
      );

      // Restore media links.
      await restoreMediaDiveLinks(
        _db,
        _sync,
        snapshot.mediaDiveIds,
        snapshot.mergedDiveId,
      );

      // Routes and the other records back on their sources (issue #3918).
      await _navTracks.restoreLinks(
        snapshot.navTrackRows,
        survivingDiveId: mergedId,
      );
      await _foldLinks.restore(snapshot.linkedRows, now: now);
      // Dive Lab scenarios back on their dives and branch points. The merged
      // dive is gone, and one saved on it since goes with it.
      await _scenarios.restore(
        captured: snapshot.scenarioRows,
        current: scenariosNow,
        survivingDiveId: null,
        offsets: snapshot.foldedDives,
        now: now,
      );
      // Credits, plan links, photo tags' sightings and finding dismissals,
      // which the merge moved or cascaded away.
      await DiveFoldCredits(_db, _sync).restore(
        credits: snapshot.courseCreditRows,
        creditCourses: snapshot.creditCourses,
        planLinks: snapshot.planLinks,
        keptDiveId: mergedId,
        foldOrder: [...snapshot.foldedDives.keys],
        keptCreditsBefore: creditsNow,
        keptDiveSurvives: false,
        now: now,
      );
      await DiveFoldTripCosts(_db, _sync).restore(
        links: snapshot.tripCostLinks,
        keptDiveId: mergedId,
        keptLinksBefore: costLinksNow,
        keptDiveSurvives: false,
        now: now,
      );
      await restoreSightingTags(
        _db,
        _sync,
        snapshot.speciesTagRows,
        keptDiveId: mergedId,
        before: tagsNow,
        now: now,
      );
      await snapshot.findings.restore(_db, _sync, now: now, since: findingsNow);
    });

    SyncEventBus.notifyLocalChange();
  }
}

/// One profile series being assembled for the merged dive: an original
/// series re-based onto the merged timeline, plus any gap-fill samples
/// appended onto its chosen host (see [DiveMergeService._adjacentDraft]).
/// [samples] is growable and mutated only by [DiveMergeService.apply]
/// before the single insert. [synthetic] marks a gap-fill draft created
/// because neither adjacent segment had a series to host it: it carries no
/// real source, so [DiveMergeService.apply] gives it a null sourceId rather
/// than resolving one through `mergedSourceIdFor`.
class _SeriesDraft {
  _SeriesDraft({
    required this.diveId,
    required this.computerId,
    required this.sourceId,
    required this.isPrimary,
    required this.samples,
    this.activatedAt = const Value.absent(),
    this.isEdit,
    this.synthetic = false,
  });

  final String diveId;
  final String? computerId;
  final String? sourceId;
  final bool isPrimary;

  /// The original series' activation time, carried so the merged copies
  /// rank as the originals did (issue #3189); absent for a synthetic fill.
  final Value<int?> activatedAt;

  /// The original series' `is_edit`, carried so a merged edit stays one
  /// (issue #4386); false for a synthetic fill.
  final bool? isEdit;
  final bool synthetic;
  final List<ProfileSample> samples;
}
