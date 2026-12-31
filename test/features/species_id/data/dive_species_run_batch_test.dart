import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';

/// What a run over many dives asks of one dive's run (issue #5127): only
/// the media on this device, one History entry, and no state left behind.
void main() {
  late List<String> asked;
  late List<String> askedWhereHeld;
  late Set<String> notHere;
  late Set<String> upToDate;
  late Object? libraryFailure;
  late List<({List<String> items, String? operationId})> applied;
  late int operationAsks;
  late DiveSpeciesRun run;

  MediaItem item(String id, {MediaType type = MediaType.photo}) => MediaItem(
    id: id,
    diveId: 'd1',
    mediaType: type,
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() {
    asked = [];
    askedWhereHeld = [];
    notHere = {};
    upToDate = {};
    libraryFailure = null;
    applied = [];
    operationAsks = 0;
    run = DiveSpeciesRun(
      mediaForDive: (_) async => [
        item('p1'),
        item('p2'),
        item('v1', type: MediaType.video),
      ],
      diveLocation: (_) async => (exists: true, site: null, entry: null),
      request: (item, _) async {
        asked.add(item.id);
        return RunItemOutcome.done;
      },
      cancel: (_) {},
      applyAll: (items, _) async {
        applied.add((
          items: [for (final i in items) i.mediaId],
          operationId: null,
        ));
        return 1;
      },
      applyAllInto: (items, _, operationId) async {
        applied.add((
          items: [for (final i in items) i.mediaId],
          operationId: operationId,
        ));
        return {'sp1', 'sp2'};
      },
      onDevice: (item) async {
        askedWhereHeld.add(item.id);
        if (libraryFailure != null && item.id == 'p2') throw libraryFailure!;
        return !notHere.contains(item.id);
      },
      upToDate: (items, _) async => {
        for (final m in items)
          if (upToDate.contains(m.id)) m.id,
      },
      databaseGeneration: () => 0,
    );
  });
  tearDown(() => run.dispose());

  Future<String> batch() async {
    operationAsks++;
    return 'batch';
  }

  test('only on this device leaves the rest out of the run', () async {
    notHere = {'p2', 'v1'};

    await run.start('d1', onDeviceOnly: true);

    expect(asked, ['p1']);
    final s = run.stateOf('d1')!;
    expect(s.phase, DiveRunPhase.finished);
    expect(s.total, 1);
    expect(s.done, 1);
    expect(s.summary.notOnDevice, 2);
    // The video left out is told apart, for a batch taking only the
    // photos' part of the run (issue #5406).
    expect(s.summary.videosNotOnDevice, 1);
    expect(applied.single.items, ['p1']);
  });

  test('only on this device keeps what is up to date: asking it downloads '
      'nothing, and its open suggestions can still be tagged', () async {
    notHere = {'p1', 'p2', 'v1'};
    upToDate = {'p2'};

    await run.start('d1', onDeviceOnly: true, operationId: batch);

    expect(asked, ['p2']);
    expect(askedWhereHeld, isNot(contains('p2')));
    final s = run.stateOf('d1')!;
    expect(s.summary.notOnDevice, 2);
    expect(applied.single.items, ['p2']);
  });

  test('a library lookup that fails costs that item, not the dive', () async {
    libraryFailure = StateError('photo library');

    await run.start('d1', onDeviceOnly: true);

    expect(asked, ['p1', 'v1']);
    final s = run.stateOf('d1')!;
    expect(s.phase, DiveRunPhase.finished);
    expect(s.summary.notOnDevice, 1);
  });

  test('without the choice nothing is asked where it is held', () async {
    notHere = {'p2'};

    await run.start('d1');

    expect(askedWhereHeld, isEmpty);
    expect(asked, ['p1', 'p2', 'v1']);
    expect(run.stateOf('d1')!.summary.notOnDevice, 0);
  });

  test('nothing on this device finishes with nothing looked at', () async {
    notHere = {'p1', 'p2', 'v1'};

    await run.start('d1', onDeviceOnly: true);

    expect(asked, isEmpty);
    expect(applied, isEmpty);
    final s = run.stateOf('d1')!;
    expect(s.phase, DiveRunPhase.finished);
    expect(s.total, 0);
    expect(s.summary.notOnDevice, 3);
  });

  test('an operation files the apply under it, asked only when it applies, '
      'and the species are named', () async {
    final done = run.start('d1', operationId: batch);
    expect(operationAsks, 0);
    await done;

    expect(operationAsks, 1);
    expect(applied.single.operationId, 'batch');
    final summary = run.stateOf('d1')!.summary;
    expect(summary.speciesTagged, 2);
    expect(summary.taggedSpeciesIds, {'sp1', 'sp2'});
  });

  test('without an operation the dive applies on its own', () async {
    await run.start('d1');

    expect(applied.single.operationId, isNull);
    expect(run.stateOf('d1')!.summary.speciesTagged, 1);
    expect(run.stateOf('d1')!.summary.taggedSpeciesIds, isEmpty);
  });

  test('forget drops a finished dive', () async {
    await run.start('d1');

    run.forget('d1');

    expect(run.stateOf('d1'), isNull);
    expect(run.state.containsKey('d1'), isFalse);
  });

  test('forget leaves a dive whose run is still going', () async {
    final done = run.start('d1');

    run.forget('d1');

    expect(run.stateOf('d1'), isNotNull);
    await done;
  });

  test('a dive whose run is queued is reported as such', () async {
    expect(run.isQueuedOrRunning('d1'), isFalse);
    final done = run.start('d1');
    expect(run.isQueuedOrRunning('d1'), isTrue);
    await done;
    expect(run.isQueuedOrRunning('d1'), isFalse);
  });
  group('downloading only to look, and deleting again', () {
    late List<String> events;
    late Map<String, List<RunItemOutcome>> outcomes;
    late DiveSpeciesRun held;

    setUp(() {
      events = [];
      outcomes = {};
      held = DiveSpeciesRun(
        mediaForDive: (_) async => [item('p1'), item('p2')],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          events.add('ask ${item.id}');
          final queued = outcomes[item.id];
          return queued == null || queued.isEmpty
              ? RunItemOutcome.done
              : queued.removeAt(0);
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        holdDownloads: (item) async {
          events.add('hold ${item.id}');
          return () async => events.add('release ${item.id}');
        },
        databaseGeneration: () => 0,
      );
    });
    tearDown(() => held.dispose());

    test('each item is noted before it is asked and cleared once looked '
        'at', () async {
      await held.start('d1', discardDownloads: true);

      expect(events, [
        'hold p1',
        'ask p1',
        'release p1',
        'hold p2',
        'ask p2',
        'release p2',
      ]);
    });

    test('an item put back keeps its download until it is looked at', () async {
      outcomes['p1'] = [RunItemOutcome.notForeground];

      await held.start('d1', discardDownloads: true);

      expect(events.take(4), ['hold p1', 'ask p1', 'ask p1', 'release p1']);
    });

    test('without the choice nothing is noted or cleared', () async {
      await held.start('d1');

      expect(events, ['ask p1', 'ask p2']);
    });

    test('a cancelled run still clears the item in progress', () async {
      held.dispose();
      late DiveSpeciesRun cancelling;
      cancelling = DiveSpeciesRun(
        mediaForDive: (_) async => [item('p1'), item('p2')],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          events.add('ask ${item.id}');
          cancelling.cancel('d1');
          return RunItemOutcome.done;
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        holdDownloads: (item) async {
          events.add('hold ${item.id}');
          return () async => events.add('release ${item.id}');
        },
        databaseGeneration: () => 0,
      );
      held = cancelling;

      await cancelling.start('d1', discardDownloads: true);

      expect(events, ['hold p1', 'ask p1', 'release p1']);
    });

    test('noting what is there failing costs nothing', () async {
      held.dispose();
      held = DiveSpeciesRun(
        mediaForDive: (_) async => [item('p1')],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          events.add('ask ${item.id}');
          return RunItemOutcome.done;
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        holdDownloads: (_) async => throw StateError('cache gone'),
        databaseGeneration: () => 0,
      );

      await held.start('d1', discardDownloads: true);

      expect(events, ['ask p1']);
      expect(held.stateOf('d1')!.phase, DiveRunPhase.finished);
    });

    test('a request that fails still clears its download', () async {
      held.dispose();
      held = DiveSpeciesRun(
        mediaForDive: (_) async => [item('p1'), item('p2')],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          events.add('ask ${item.id}');
          throw StateError('model crashed');
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        holdDownloads: (item) async {
          events.add('hold ${item.id}');
          return () async => events.add('release ${item.id}');
        },
        databaseGeneration: () => 0,
      );

      await held.start('d1', discardDownloads: true);

      expect(events, ['hold p1', 'ask p1', 'release p1']);
    });

    test('cancelled while its downloads are noted, the item is never '
        'asked', () async {
      held.dispose();
      late DiveSpeciesRun cancelling;
      cancelling = DiveSpeciesRun(
        mediaForDive: (_) async => [item('p1'), item('p2')],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          events.add('ask ${item.id}');
          return RunItemOutcome.done;
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        holdDownloads: (item) async {
          events.add('hold ${item.id}');
          if (item.id == 'p2') cancelling.cancel('d1');
          return () async => events.add('release ${item.id}');
        },
        databaseGeneration: () => 0,
      );
      held = cancelling;

      await cancelling.start('d1', discardDownloads: true);

      expect(events, [
        'hold p1',
        'ask p1',
        'release p1',
        'hold p2',
        'release p2',
      ]);
      expect(cancelling.stateOf('d1')!.phase, DiveRunPhase.cancelled);
    });
  });
}
