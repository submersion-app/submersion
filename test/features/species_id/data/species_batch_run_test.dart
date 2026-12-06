import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// Find species over many dives (issue #5127): one dive at a time, one
/// History entry, and nothing left queued in the dive runs.
void main() {
  late Map<String, List<MediaItem>> media;
  late List<String> asked;
  late List<String> cancelled;
  late List<({String diveId, String operationId})> applied;
  late Map<String, Set<String>> speciesOf;
  late Set<String> reverted;
  late int generation;
  late int ids;
  void Function()? afterApply;
  Completer<void>? gate;
  late DiveSpeciesRun runs;
  late SpeciesBatchRun batch;
  late List<SpeciesBatchRemaining?> remembered;
  late List<String> heldFor;

  MediaItem item(String id, String diveId) => MediaItem(
    id: id,
    diveId: diveId,
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  SpeciesBatchPlan plan(List<String> dives) => SpeciesBatchPlan(
    dives: [
      for (final d in dives)
        PlannedDive(
          diveId: d,
          items: media[d]!.length,
          toLookAt: media[d]!.length,
        ),
    ],
  );

  setUp(() {
    media = {
      'd1': [item('a1', 'd1'), item('a2', 'd1')],
      'd2': [item('b1', 'd2')],
      'd3': [item('c1', 'd3'), item('c2', 'd3'), item('c3', 'd3')],
    };
    asked = [];
    cancelled = [];
    applied = [];
    speciesOf = {
      'a1': {'grouper'},
      'b1': {'grouper', 'moray'},
    };
    reverted = {};
    generation = 0;
    ids = 0;
    afterApply = null;
    gate = null;
    remembered = [];
    heldFor = [];
    runs = DiveSpeciesRun(
      mediaForDive: (diveId) async => media[diveId] ?? const [],
      diveLocation: (_) async => (exists: true, site: null, entry: null),
      request: (item, _) async {
        asked.add(item.id);
        await gate?.future;
        return RunItemOutcome.done;
      },
      cancel: (mediaId) => cancelled.add(mediaId),
      applyAll: (_, _) async => 0,
      applyAllInto: (items, _, operationId) async {
        applied.add((diveId: items.first.mediaId, operationId: operationId));
        afterApply?.call();
        return {for (final i in items) ...?speciesOf[i.mediaId]};
      },
      holdDownloads: (item) async {
        heldFor.add(item.id);
        return () async {};
      },
      databaseGeneration: () => generation,
    );
    batch = SpeciesBatchRun(
      runs: () => runs,
      databaseGeneration: () => generation,
      isReverted: (operationId) async => reverted.contains(operationId),
      newOperationId: () => 'op${ids++}',
      remember: (remaining) async => remembered.add(remaining),
    );
  });
  tearDown(() {
    batch.dispose();
    runs.dispose();
  });

  test('runs the dives one after another, all under one entry', () async {
    expect(batch.start(plan(['d1', 'd2', 'd3'])), isTrue);
    await batch.done;

    expect(asked, ['a1', 'a2', 'b1', 'c1', 'c2', 'c3']);
    expect(applied.map((a) => a.operationId).toSet(), {'op0'});
    final s = batch.state!;
    expect(s.phase, SpeciesBatchPhase.finished);
    expect(s.divesDone, 3);
    expect(s.itemsDone, 6);
    expect(s.summary.photos, 6);
  });

  test('deleting downloads again reaches the run of every dive', () async {
    batch.start(plan(['d1', 'd2']), discardDownloads: true);
    await batch.done;
    expect(heldFor, ['a1', 'a2', 'b1']);
  });

  test('without the choice no download is noted', () async {
    batch.start(plan(['d1', 'd2']));
    await batch.done;
    expect(heldFor, isEmpty);
  });

  test('a species tagged on several dives counts once', () async {
    batch.start(plan(['d1', 'd2']));
    await batch.done;

    expect(batch.state!.summary.speciesTagged, 2);
    expect(batch.state!.summary.taggedSpeciesIds, {'grouper', 'moray'});
  });

  test('only one dive is ever queued in the dive runs', () async {
    gate = Completer<void>();
    batch.start(plan(['d1', 'd2', 'd3']));
    await pumpEventQueue();

    expect(runs.isQueuedOrRunning('d1'), isTrue);
    expect(runs.isQueuedOrRunning('d2'), isFalse);
    expect(batch.isPending('d2'), isTrue);
    expect(batch.isPending('d1'), isFalse);
    gate!.complete();
    await batch.done;
  });

  test('finished dives leave no state behind in the dive runs', () async {
    batch.start(plan(['d1', 'd2']));
    await batch.done;

    expect(runs.state, isEmpty);
  });

  test('a second start while one runs is refused', () async {
    gate = Completer<void>();
    batch.start(plan(['d1']));
    await pumpEventQueue();

    expect(batch.start(plan(['d2'])), isFalse);
    gate!.complete();
    await batch.done;
    expect(asked, ['a1', 'a2']);
  });

  test('a new start after one ended is accepted', () async {
    batch.start(plan(['d1']));
    await batch.done;

    expect(batch.start(plan(['d2'])), isTrue);
    await batch.done;
    expect(applied.last.operationId, 'op1');
  });

  test('cancel stops after the item in progress and drops the rest', () async {
    gate = Completer<void>();
    batch.start(plan(['d1', 'd2', 'd3']));
    await pumpEventQueue();

    batch.cancel();
    // Seen at once, before the item in progress ends.
    expect(batch.state!.stopping, isTrue);
    expect(batch.state!.isActive, isTrue);
    gate!.complete();
    await batch.done;

    expect(asked, ['a1']);
    expect(cancelled, ['a1']);
    expect(batch.state!.phase, SpeciesBatchPhase.cancelled);
    expect(batch.isPending('d2'), isFalse);
    // What it looked at is kept, in the batch's entry.
    expect(applied.single.operationId, 'op0');
  });

  test('another logbook ends the batch', () async {
    gate = Completer<void>();
    batch.start(plan(['d1', 'd2']));
    await pumpEventQueue();

    generation = 1;
    gate!.complete();
    await batch.done;

    expect(asked, ['a1']);
    expect(applied, isEmpty);
    expect(batch.state!.phase, SpeciesBatchPhase.cancelled);
  });

  test('an entry the diver undid is not added to', () async {
    // Undone right after the first dive applied into it.
    afterApply = () => reverted = {'op0'};

    batch.start(plan(['d1', 'd2']));
    await batch.done;

    expect(applied.map((a) => a.operationId).toList(), ['op0', 'op1']);
  });

  test('an entry whose state cannot be read is not added to', () async {
    batch.dispose();
    var asks = 0;
    batch = SpeciesBatchRun(
      runs: () => runs,
      databaseGeneration: () => generation,
      isReverted: (_) async {
        if (asks++ > 0) throw StateError('locked');
        return false;
      },
      newOperationId: () => 'op${ids++}',
    );

    batch.start(plan(['d1', 'd2']));
    await batch.done;

    expect(applied.map((a) => a.operationId).toList(), ['op0', 'op1']);
  });

  test(
    'undone while a dive runs: that dive applies into a new entry',
    () async {
      gate = Completer<void>();
      batch.start(plan(['d1']));
      await pumpEventQueue();

      reverted = {'op0'};
      gate!.complete();
      await batch.done;

      expect(applied.single.operationId, 'op1');
    },
  );

  test('a dive whose card run is queued is waited for, not run twice, and '
      'keeps its result', () async {
    gate = Completer<void>();
    final card = runs.start('d2');
    batch.start(plan(['d2', 'd3']));
    await pumpEventQueue();
    gate!.complete();
    await card;
    await batch.done;

    expect(asked, ['b1', 'c1', 'c2', 'c3']);
    expect(batch.state!.divesDone, 2);
    expect(runs.stateOf('d2'), isNotNull);
    expect(runs.stateOf('d3'), isNull);
  });

  test('cancelling the batch leaves a card run going', () async {
    gate = Completer<void>();
    final card = runs.start('d2');
    batch.start(plan(['d2', 'd3']));
    await pumpEventQueue();

    batch.cancel();
    gate!.complete();
    await card;
    await batch.done;

    expect(cancelled, isEmpty);
    expect(asked, ['b1']);
    expect(batch.state!.phase, SpeciesBatchPhase.cancelled);
  });

  test('progress folds in the dive in progress', () async {
    gate = Completer<void>();
    batch.start(plan(['d1', 'd3']));
    await pumpEventQueue();

    final p = SpeciesBatchProgress.of(batch.state!, runs.stateOf('d1'));
    expect(p.diveNumber, 1);
    expect(p.diveCount, 2);
    expect(p.itemsTotal, 5);
    expect(p.itemsDone, 0);
    gate!.complete();
    await batch.done;
    final end = SpeciesBatchProgress.of(batch.state!, null);
    expect(end.itemsDone, 5);
    expect(end.fraction, 1);
    expect(end.diveNumber, 2);
  });

  test('a batch handing over its first dive reads dive 1, never 0', () {
    const starting = SpeciesBatchRunState(diveCount: 3, itemsPlanned: 9);

    expect(SpeciesBatchProgress.of(starting, null).diveNumber, 1);
  });

  test('looking at everything again runs every dive fresh and tags '
      'nothing, as Check again does', () async {
    batch.start(plan(['d1', 'd2']), fresh: true);
    await batch.done;

    expect(asked, ['a1', 'a2', 'b1']);
    expect(applied, isEmpty);
    expect(batch.state!.phase, SpeciesBatchPhase.finished);
  });

  test('an empty plan finishes at once', () async {
    expect(batch.start(const SpeciesBatchPlan()), isTrue);
    await batch.done;
    expect(batch.state!.phase, SpeciesBatchPhase.finished);
    expect(asked, isEmpty);
  });
  group('what it keeps to carry on after a restart', () {
    /// The dives not finished yet, as a store reads them back.
    List<String>? diveIds(SpeciesBatchRemaining? r) =>
        r?.dives.skip(r.done).map((d) => d.diveId).toList();

    test('the dives not finished, before each dive, and nothing once it '
        'ends', () async {
      batch.start(plan(['d1', 'd2', 'd3']), onDeviceOnly: true);
      await batch.done;

      expect(remembered.map(diveIds).toList(), [
        ['d1', 'd2', 'd3'],
        ['d2', 'd3'],
        ['d3'],
        null,
      ]);
      expect(remembered.first!.onDeviceOnly, isTrue);
      expect(remembered.first!.fresh, isFalse);
    });

    test(
      'hands over one list for the whole batch, and how far it got',
      () async {
        batch.start(plan(['d1', 'd2', 'd3']));
        await batch.done;

        final kept = remembered.whereType<SpeciesBatchRemaining>().toList();
        expect(kept.map((r) => r.done), [0, 1, 2]);
        // The same list each time: a store writes it once, then the count.
        expect(kept.every((r) => identical(r.dives, kept.first.dives)), isTrue);
      },
    );

    test('looking at everything again is kept too', () async {
      batch.start(plan(['d1']), fresh: true);
      await batch.done;

      expect(remembered.first!.fresh, isTrue);
    });

    test('deleting again what it downloaded is kept too', () async {
      batch.start(plan(['d1']), discardDownloads: true);
      await batch.done;

      expect(remembered.first!.discardDownloads, isTrue);
      expect(remembered.first!.onDeviceOnly, isFalse);
    });

    test('a cancelled batch keeps nothing', () async {
      gate = Completer<void>();
      batch.start(plan(['d1', 'd2']));
      await pumpEventQueue();

      batch.cancel();
      gate!.complete();
      await batch.done;

      expect(remembered.last, isNull);
    });

    test('another logbook keeps nothing', () async {
      gate = Completer<void>();
      batch.start(plan(['d1', 'd2']));
      await pumpEventQueue();

      generation = 1;
      gate!.complete();
      await batch.done;

      expect(remembered.last, isNull);
    });

    test('closing the app mid-batch keeps the dives not finished', () async {
      gate = Completer<void>();
      batch.start(plan(['d1', 'd2']));
      await pumpEventQueue();

      batch.dispose();
      gate!.complete();
      await pumpEventQueue();

      expect(remembered.map(diveIds).toList(), [
        ['d1', 'd2'],
      ]);
      // Disposed here already: tearDown must not dispose it again.
      batch = SpeciesBatchRun(
        runs: () => runs,
        databaseGeneration: () => generation,
        isReverted: (_) async => false,
        newOperationId: () => 'x',
      );
    });

    test('a failing write does not stop the batch', () async {
      batch.dispose();
      batch = SpeciesBatchRun(
        runs: () => runs,
        databaseGeneration: () => generation,
        isReverted: (_) async => false,
        newOperationId: () => 'op',
        remember: (_) async => throw StateError('disk full'),
      );

      batch.start(plan(['d1', 'd2']));
      await batch.done;

      expect(batch.state!.phase, SpeciesBatchPhase.finished);
      expect(asked, ['a1', 'a2', 'b1']);
    });

    test('a batch that fails part way ends, keeps nothing, and lets the '
        'next one start', () async {
      batch.dispose();
      var reached = 0;
      batch = SpeciesBatchRun(
        runs: () =>
            reached++ == 0 ? runs : throw StateError('dive runs are gone'),
        databaseGeneration: () => generation,
        isReverted: (_) async => false,
        newOperationId: () => 'op',
        remember: (remaining) async => remembered.add(remaining),
      );

      batch.start(plan(['d1', 'd2']));
      await batch.done;

      expect(batch.state!.phase, SpeciesBatchPhase.cancelled);
      expect(batch.state!.currentDiveId, isNull);
      expect(batch.isPending('d2'), isFalse);
      expect(remembered.last, isNull);
      expect(batch.start(plan(['d3'])), isTrue);
    });
  });

  group('photos of every dive first, then the videos (issue #5406)', () {
    MediaItem video(String id, String diveId) => MediaItem(
      id: id,
      diveId: diveId,
      mediaType: MediaType.video,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    PlannedDive planned(String d) => PlannedDive(
      diveId: d,
      items: media[d]!.length,
      toLookAt: media[d]!.length,
      videos: media[d]!.where((m) => m.mediaType == MediaType.video).length,
    );

    setUp(() {
      media = {
        'd1': [item('a1', 'd1'), video('av', 'd1')],
        'd2': [video('bv', 'd2')],
        'd3': [item('c1', 'd3')],
      };
    });

    test('a video never holds back the photos of a later dive', () async {
      batch.start(
        SpeciesBatchPlan(dives: [planned('d1'), planned('d2'), planned('d3')]),
      );
      await batch.done;

      expect(asked, ['a1', 'c1', 'av', 'bv']);
      final s = batch.state!;
      expect(s.phase, SpeciesBatchPhase.finished);
      expect(s.itemsDone, 4);
      expect(s.itemsPlanned, 4);
      expect(s.summary.photos, 2);
      expect(s.summary.videos, 2);
      // One History entry for both passes.
      expect(applied.map((a) => a.operationId).toSet(), {'op0'});
    });

    test('counts dives, not the steps they take', () async {
      batch.start(
        SpeciesBatchPlan(dives: [planned('d1'), planned('d2'), planned('d3')]),
      );
      // d1 photos, d3 photos, then d1 and d2 videos: still three dives.
      expect(batch.state!.diveCount, 3);
      await batch.done;
      expect(batch.state!.divesDone, 3);
    });

    test('a dive whose photos are done no longer waits its turn', () async {
      gate = Completer<void>();
      batch.start(
        SpeciesBatchPlan(dives: [planned('d1'), planned('d2'), planned('d3')]),
      );
      await pumpEventQueue();
      expect(batch.isPending('d1'), isFalse);
      expect(batch.isPending('d3'), isTrue);

      // a1 done: d1 has only its video left, for the second pass.
      gate!.complete();
      gate = Completer<void>();
      await pumpEventQueue();
      expect(asked.last, 'c1');
      expect(batch.isPending('d1'), isFalse);
      // d2 has only videos: it waits for the second pass.
      expect(batch.isPending('d2'), isTrue);
      gate!.complete();
      gate = null;
      await batch.done;
    });

    test('a dive its card looked at whole is not looked at again for its '
        'videos', () async {
      gate = Completer<void>();
      // The diver starts d1 from its card: photos and videos.
      unawaited(runs.start('d1'));
      batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d3')]));
      gate!.complete();
      gate = null;
      await batch.done;

      expect(asked.where((id) => id == 'av'), hasLength(1));
      final s = batch.state!;
      expect(s.summary.videos, 1);
      expect(s.itemsDone, 3);
      expect(s.itemsPlanned, 3);
      expect(s.divesDone, 2);
    });

    test(
      'a card run that stopped early leaves the videos to the batch',
      () async {
        gate = Completer<void>();
        unawaited(runs.start('d1'));
        batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d3')]));
        await pumpEventQueue();
        // The diver stops the card's run after the photo in progress.
        runs.cancel('d1');
        gate!.complete();
        gate = null;
        await batch.done;

        expect(asked, ['a1', 'c1', 'av']);
        expect(batch.state!.divesDone, 2);
      },
    );

    test('a card run that left videos out leaves them to the batch', () {
      const ended = DiveSpeciesRunState(
        diveId: 'd1',
        phase: DiveRunPhase.finished,
        total: 1,
        done: 1,
        summary: DiveRunSummary(photos: 1, notOnDevice: 1),
      );
      expect(cardRunCoversDive(ended, onDeviceOnly: false), isFalse);
      // A batch that leaves them out too has nothing more to look at.
      expect(cardRunCoversDive(ended, onDeviceOnly: true), isTrue);
      final whole = ended.copyWith(summary: const DiveRunSummary(photos: 2));
      expect(cardRunCoversDive(whole, onDeviceOnly: false), isTrue);
      expect(
        cardRunCoversDive(
          whole.copyWith(phase: DiveRunPhase.cancelled),
          onDeviceOnly: false,
        ),
        isFalse,
      );
      expect(cardRunCoversDive(null, onDeviceOnly: false), isFalse);
    });

    test('a card run started after the photo step does not count the '
        'photos twice', () async {
      gate = Completer<void>();
      batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d3')]));
      await pumpEventQueue();
      gate!.complete();
      gate = Completer<void>();
      await pumpEventQueue();
      expect(asked.last, 'c1');
      // The diver starts d1 from its card while d3's photo is looked at.
      unawaited(runs.start('d1'));
      gate!.complete();
      gate = null;
      await batch.done;

      // The batch's video step waited for the card's run, which looked at
      // a1 again: its result stays on the card.
      expect(asked, ['a1', 'c1', 'a1', 'av']);
      final s = batch.state!;
      expect(s.summary.photos, 2);
      expect(s.itemsDone, s.itemsPlanned);
      expect(s.divesDone, 2);
    });

    test('a card run that ended before the video step is not replaced by '
        'it', () async {
      media = {
        ...media,
        'd4': [item('e1', 'd4')],
      };
      gate = Completer<void>();
      batch.start(
        SpeciesBatchPlan(dives: [planned('d1'), planned('d3'), planned('d4')]),
      );
      await pumpEventQueue();
      gate!.complete();
      gate = Completer<void>();
      await pumpEventQueue();
      expect(asked.last, 'c1');
      // The diver starts d1 from its card while d3's photo is looked at: it
      // runs whole before d4's step, and has ended by d1's video step.
      unawaited(runs.start('d1'));
      gate!.complete();
      gate = null;
      await batch.done;

      expect(asked, ['a1', 'c1', 'a1', 'av', 'e1']);
      final s = batch.state!;
      expect(s.itemsDone, s.itemsPlanned);
      expect(s.divesDone, 3);
      expect(s.phase, SpeciesBatchPhase.finished);
    });

    test('a card run from before the batch does not stand in for a dive '
        'with only videos', () async {
      // The diver looked at d2 from its card before the batch started.
      await runs.start('d2');
      expect(asked, ['bv']);

      batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d2')]));
      await batch.done;

      expect(asked, ['bv', 'a1', 'av', 'bv']);
      expect(batch.state!.divesDone, 2);
    });

    test('a card run stopped before the photos were done leaves them to the '
        'batch', () async {
      media = {
        ...media,
        'd1': [item('a1', 'd1'), item('a2', 'd1'), video('av', 'd1')],
      };
      gate = Completer<void>();
      unawaited(runs.start('d1'));
      batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d3')]));
      await pumpEventQueue();
      // The diver stops the card's run while a1 is looked at.
      runs.cancel('d1');
      gate!.complete();
      gate = null;
      await batch.done;

      expect(asked, containsAllInOrder(['a1', 'a2', 'c1', 'av']));
      final s = batch.state!;
      expect(s.divesDone, 2);
      expect(s.itemsDone, s.itemsPlanned);
    });

    test('a card run that looked at the photos but stopped in the videos '
        'counts only the photos', () {
      const ended = DiveSpeciesRunState(
        diveId: 'd1',
        phase: DiveRunPhase.cancelled,
        total: 3,
        done: 2,
        summary: DiveRunSummary(photos: 2),
      );
      expect(cardRunCoversPhotos(ended, photos: 2), isTrue);
      expect(cardRunCoversPhotos(ended, photos: 3), isFalse);
      expect(cardRunCoversPhotos(null, photos: 0), isFalse);
    });

    test('a batch that checks again takes only a card run that did too '
        '(issue #5406)', () {
      const plain = DiveSpeciesRunState(
        diveId: 'd1',
        phase: DiveRunPhase.finished,
        total: 2,
        done: 2,
        summary: DiveRunSummary(photos: 2),
      );
      const checkedAgain = DiveSpeciesRunState(
        diveId: 'd1',
        phase: DiveRunPhase.finished,
        total: 2,
        done: 2,
        summary: DiveRunSummary(photos: 2),
        fresh: true,
      );
      expect(
        cardRunCoversDive(plain, onDeviceOnly: false, fresh: true),
        isFalse,
      );
      expect(
        cardRunCoversDive(checkedAgain, onDeviceOnly: false, fresh: true),
        isTrue,
      );
      // A batch that does not check again takes either.
      expect(cardRunCoversDive(plain, onDeviceOnly: false), isTrue);
      expect(cardRunCoversDive(checkedAgain, onDeviceOnly: false), isTrue);
      expect(cardRunCoversPhotos(plain, photos: 2, fresh: true), isFalse);
      expect(cardRunCoversPhotos(checkedAgain, photos: 2, fresh: true), isTrue);
      // The flag outlives the run's own updates.
      expect(checkedAgain.copyWith(done: 1).fresh, isTrue);
    });

    test('the photos\' part of a run leaves out what its videos came to '
        '(issue #5406)', () {
      const summary = DiveRunSummary(
        photos: 2,
        videos: 1,
        speciesTagged: 3,
        unreadable: 3,
        notOnDevice: 2,
        taggedSpeciesIds: {'sp'},
        videosUnreadable: 1,
        videosNotOnDevice: 2,
      );
      expect(
        summary.photosOnly(),
        const DiveRunSummary(
          photos: 2,
          speciesTagged: 3,
          unreadable: 2,
          taggedSpeciesIds: {'sp'},
        ),
      );
    });

    test('a batch stopped while it waits for a card run that left the '
        'photos undone counts none of that run', () async {
      media = {
        ...media,
        'd1': [item('a1', 'd1'), item('a2', 'd1'), video('av', 'd1')],
      };
      gate = Completer<void>();
      unawaited(runs.start('d1'));
      batch.start(SpeciesBatchPlan(dives: [planned('d1'), planned('d3')]));
      await pumpEventQueue();
      // The diver stops the card's run while a1 is looked at, and the batch.
      runs.cancel('d1');
      batch.cancel();
      gate!.complete();
      gate = null;
      await batch.done;

      final s = batch.state!;
      expect(s.phase, SpeciesBatchPhase.cancelled);
      expect(s.itemsDone, 0);
      expect(s.summary.photos, 0);
    });

    test('a run waiting for the device to cool down does not hold auto '
        'sync; one going or paused for the background does', () {
      const going = DiveSpeciesRunState(
        diveId: 'd1',
        phase: DiveRunPhase.running,
      );
      expect(going.holdsAutoSync, isTrue);
      expect(
        going
            .copyWith(
              phase: DiveRunPhase.paused,
              pauseReason: () => DiveRunPause.background,
            )
            .holdsAutoSync,
        isTrue,
      );
      expect(
        going
            .copyWith(
              phase: DiveRunPhase.paused,
              pauseReason: () => DiveRunPause.tooHot,
            )
            .holdsAutoSync,
        isFalse,
      );
      expect(
        going.copyWith(phase: DiveRunPhase.finished).holdsAutoSync,
        isFalse,
      );
    });

    test('keeps the steps for a restart, which carries on in the same '
        'pass', () async {
      batch.start(
        SpeciesBatchPlan(dives: [planned('d1'), planned('d2'), planned('d3')]),
      );
      await batch.done;

      final first = remembered.first!;
      expect(
        [for (final d in first.dives) (d.diveId, d.only)],
        [
          ('d1', MediaType.photo),
          ('d3', null),
          ('d1', MediaType.video),
          ('d2', MediaType.video),
        ],
      );

      // Carried on from its third step: the videos only.
      asked.clear();
      batch.start(SpeciesBatchPlan(dives: first.dives.sublist(2)));
      await batch.done;
      expect(asked, ['av', 'bv']);
    });

    test('a plan without videos runs as it always did', () async {
      media = {
        'd1': [item('a1', 'd1')],
        'd3': [item('c1', 'd3')],
      };
      final dives = [planned('d1'), planned('d3')];
      batch.start(SpeciesBatchPlan(dives: dives));
      await batch.done;
      expect(remembered.first!.dives, dives);
    });
  });
}
