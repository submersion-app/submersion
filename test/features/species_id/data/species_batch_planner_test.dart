import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/species_batch_planner.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// Counting what Find species over many dives will do, before it starts
/// (issue #5127).
void main() {
  late Map<String, List<MediaItem>> media;
  late Set<String> upToDate;
  late Set<String> openSuggestions;
  late bool canApply;
  late Set<String> libraryHere;
  late List<List<String>> chunksAsked;
  late List<GeoPoint?> locationsAsked;
  Set<String>? diversNeeded;

  MediaItem item(
    String id,
    String diveId, {
    MediaType type = MediaType.photo,
    String? path,
    String? asset,
  }) => MediaItem(
    id: id,
    diveId: diveId,
    mediaType: type,
    localPath: path,
    platformAssetId: asset,
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  SpeciesBatchPlanner planner({int chunkSize = 250}) => SpeciesBatchPlanner(
    mediaForDives: (ids) async {
      chunksAsked.add(ids);
      return {for (final id in ids) id: media[id] ?? const []};
    },
    placesOf: (ids) async => {
      for (final id in ids)
        id: (exists: true, site: const GeoPoint(20, -87), entry: null),
    },
    upToDate: (items, locationOf) async {
      locationsAsked.addAll(items.map(locationOf));
      return {
        for (final m in items)
          if (upToDate.contains(m.id)) m.id,
      };
    },
    withOpenSuggestions: (ids) async => {
      for (final id in ids)
        if (openSuggestions.contains(id)) id,
    },
    canApply: () => canApply,
    libraryOriginalHere: (m) async => libraryHere.contains(m.id),
    fileExists: (path) => path == '/here.jpg',
    diversNeeded: diversNeeded == null
        ? null
        : (items) async => {
            for (final m in items)
              if (diversNeeded!.contains(m.id)) m.id,
          },
    chunkSize: chunkSize,
  );

  setUp(() {
    media = {
      'd1': [
        item('a1', 'd1', path: '/here.jpg'),
        item('a2', 'd1', type: MediaType.video, path: '/gone.mp4'),
        item('a3', 'd1', type: MediaType.instructorSignature),
      ],
      'd2': [item('b1', 'd2', path: '/here.jpg')],
      'd3': [item('c1', 'd3', asset: 'PH-1'), item('c2', 'd3', asset: 'PH-2')],
      'd4': const [],
    };
    upToDate = {};
    openSuggestions = {};
    canApply = false;
    libraryHere = {'c1'};
    chunksAsked = [];
    locationsAsked = [];
    diversNeeded = null;
  });

  group('divers (issue #5887)', () {
    test('counts divers-only items', () async {
      upToDate = {'a1', 'a2', 'b1'};
      diversNeeded = {'a2', 'b1'};

      final plan = await planner().plan(['d1', 'd2']).last;

      expect(plan.dives.map((d) => d.diveId), ['d1', 'd2']);
      expect(plan.dives.map((d) => d.diversOnly), [1, 1]);
      expect(plan.toLookAt, 2);
      expect(plan.diversOnly, 2);
      // The video not on this device is downloaded for its divers.
      expect(plan.notOnDevice, 1);
    });

    test('planner counts no divers without a detector', () async {
      upToDate = {'a1', 'a2', 'b1'};

      final plan = await planner().plan(['d1', 'd2']).last;

      expect(plan.dives, isEmpty);
      expect(plan.diversOnly, 0);
    });

    test('Home\'s hint counts no divers', () async {
      upToDate = {'a1', 'a2', 'b1'};
      diversNeeded = {'a2', 'b1'};

      final plan = await planner()
          .plan(['d1', 'd2'], countNotOnDevice: false, withDivers: false)
          .last;

      expect(plan.dives, isEmpty);
    });
  });

  test('counts photos and videos of every dive, in order', () async {
    final plan = await planner().plan(['d1', 'd2', 'd3', 'd4']).last;

    expect(plan.dives.map((d) => d.diveId), ['d1', 'd2', 'd3']);
    // A signature is neither: it is not looked at.
    expect(plan.dives.first.items, 2);
    // Its videos, run after the photos of every dive (issue #5406).
    expect(plan.dives.map((d) => d.videos), [1, 0, 0]);
    expect(plan.recheckDives.map((d) => d.videos), [1, 0, 0]);
    expect(plan.toLookAt, 5);
    expect(plan.items, 5);
    expect(plan.divesAsked, 4);
    // a2's file is gone, c2's original is only in the cloud.
    expect(plan.notOnDevice, 2);
  });

  test('counted from a moment, an old open suggestion does not keep a dive '
      'with nothing new in', () async {
    canApply = true;
    MediaItem added(String id, int millis) => MediaItem(
      id: id,
      diveId: 'd6',
      mediaType: MediaType.photo,
      localPath: '/here.jpg',
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.fromMillisecondsSinceEpoch(millis),
      updatedAt: DateTime.utc(2026),
    );
    media['d6'] = [added('old', 1000), added('new', 3000)];
    upToDate = {'old', 'new'};
    openSuggestions = {'old'};

    expect(
      (await planner().plan(['d6'], addedAfter: 2000).last).dives,
      isEmpty,
    );
    // Without a moment, the open suggestion still brings the dive in.
    expect((await planner().plan(['d6']).last).dives, hasLength(1));
  });

  test('counted from a moment, only media added since is to look at: '
      'Home\'s hint offers what is new', () async {
    MediaItem added(String id, int millis) => MediaItem(
      id: id,
      diveId: 'd5',
      mediaType: MediaType.photo,
      localPath: '/here.jpg',
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.fromMillisecondsSinceEpoch(millis),
      updatedAt: DateTime.utc(2026),
    );
    media['d5'] = [
      added('old1', 1000),
      added('old2', 1500),
      added('new', 3000),
    ];

    final plan = await planner().plan(['d5'], addedAfter: 2000).last;

    expect(plan.toLookAt, 1);
    // The dive's progress still counts through all of its items.
    expect(plan.items, 3);
    final everything = await planner().plan(['d5']).last;
    expect(everything.toLookAt, 3);
  });

  test('a dive with everything up to date is left out', () async {
    upToDate = {'b1'};

    final plan = await planner().plan(['d1', 'd2']).last;

    expect(plan.dives.map((d) => d.diveId), ['d1']);
  });

  test('without counting what is not here, the library is not asked', () async {
    var asked = 0;
    final counting = SpeciesBatchPlanner(
      mediaForDives: (ids) async => {for (final id in ids) id: media[id]!},
      placesOf: (ids) async => {
        for (final id in ids) id: (exists: true, site: null, entry: null),
      },
      upToDate: (_, _) async => const {},
      withOpenSuggestions: (_) async => const {},
      canApply: () => false,
      libraryOriginalHere: (_) async {
        asked++;
        return false;
      },
      fileExists: (_) => false,
    );

    final plan = await counting.plan(['d1'], countNotOnDevice: false).last;

    expect(asked, 0);
    expect(plan.notOnDevice, 0);
    expect(plan.dives.single.toLookAt, plan.dives.single.items);
  });

  test('up to date media are not counted as to download', () async {
    upToDate = {'a2'};

    final plan = await planner().plan(['d1']).last;

    expect(plan.dives.single.items, 2);
    expect(plan.dives.single.toLookAt, 1);
    expect(plan.notOnDevice, 0);
  });

  test('an up to date dive with open suggestions stays when the run can '
      'tag them', () async {
    upToDate = {'b1'};
    openSuggestions = {'b1'};
    canApply = true;

    final plan = await planner().plan(['d2']).last;

    expect(plan.dives.single.diveId, 'd2');
    expect(plan.dives.single.toLookAt, 0);
    expect(plan.toLookAt, 0);
    expect(plan.isEmpty, isFalse);
  });

  test('but not when auto-apply cannot tag', () async {
    upToDate = {'b1'};
    openSuggestions = {'b1'};

    final plan = await planner().plan(['d2']).last;

    expect(plan.isEmpty, isTrue);
  });

  test('asks in chunks and reports after each', () async {
    final plans = await planner(
      chunkSize: 2,
    ).plan(['d1', 'd2', 'd3', 'd4']).toList();

    expect(chunksAsked, [
      ['d1', 'd2'],
      ['d3', 'd4'],
    ]);
    expect(plans.map((p) => p.divesAsked), [2, 4]);
    expect(plans.last.dives, hasLength(3));
  });

  test('names media by their dive site', () async {
    await planner().plan(['d2']).last;

    expect(locationsAsked, [const GeoPoint(20, -87)]);
  });

  test('no dives make an empty plan', () async {
    final plan = await planner().plan(const []).last;

    expect(plan, const SpeciesBatchPlan());
  });

  group('looking at everything again', () {
    test('holds every dive with media, each in full', () async {
      upToDate = {'a1', 'b1'};

      final plan = await planner().plan(['d1', 'd2', 'd3', 'd4']).last;

      // d2 is up to date: left out of the run, kept for looking again.
      expect(plan.dives.map((d) => d.diveId), ['d1', 'd3']);
      final again = plan.recheck;
      expect(again.dives.map((d) => d.diveId), ['d1', 'd2', 'd3']);
      expect(again.toLookAt, 5);
      expect(plan.canRecheck, isTrue);
    });

    test('counts every original not on this device, checked or not', () async {
      upToDate = {'a2', 'c2'};

      final plan = await planner().plan(['d1', 'd3']).last;

      // a2 and c2 are up to date: only looking again would open them.
      expect(plan.notOnDevice, 0);
      expect(plan.recheck.notOnDevice, 2);
    });

    test('nothing checked yet: nothing more to look at again', () async {
      final plan = await planner().plan(['d1', 'd2']).last;

      expect(plan.canRecheck, isFalse);
    });

    test(
      'everything checked: the run is empty, looking again is not',
      () async {
        upToDate = {'b1'};

        final plan = await planner().plan(['d2']).last;

        expect(plan.isEmpty, isTrue);
        expect(plan.canRecheck, isTrue);
        expect(plan.recheck.dives.single.diveId, 'd2');
      },
    );

    test('chunks add up', () async {
      upToDate = {'a1'};

      final plan = await planner(chunkSize: 1).plan(['d1', 'd2', 'd3']).last;

      expect(plan.recheck.dives, hasLength(3));
      expect(plan.recheck.notOnDevice, 2);
    });
  });
}
