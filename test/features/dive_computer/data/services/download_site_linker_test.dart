import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';

void main() {
  const metre = 1 / 111195.0;
  const origin = GeoPoint(46.5, 7.5);
  GeoPoint north(double metres) =>
      GeoPoint(origin.latitude + metres * metre, origin.longitude);

  final now = DateTime.utc(2026, 7, 1, 15);
  final reef = DiveSite(id: 'reef', name: 'Reef', location: north(30));

  late Map<String, Dive> dives;
  late List<String?> sitesReadFor;
  late List<String> changeLogLabels;
  late List<Map<String, GeoPoint>> recorded;
  late StreamController<PhoneFix> positions;
  late int capturesMade;
  late DownloadSiteLinkSettings settings;

  /// What a profile chose itself; any other has [settings]. Null: cannot be
  /// read.
  late Map<String?, DownloadSiteLinkSettings?> settingsOf;
  late List<PhoneFix?> fixesGiven;
  late List<(String, Set<String>)> operationsUndone;
  late bool operationReverts;
  late Completer<void> settingsLoaded;

  /// Dives whose unlink fails once, as while another write holds the
  /// database.
  late Set<String> unlinkFailsOnce;

  setUp(() {
    dives = {};
    sitesReadFor = [];
    changeLogLabels = [];
    recorded = [];
    positions = StreamController<PhoneFix>.broadcast();
    capturesMade = 0;
    settings = (enabled: true, usePhone: true, radiusMeters: 100);
    settingsOf = {};
    fixesGiven = [];
    operationsUndone = [];
    operationReverts = true;
    settingsLoaded = Completer<void>()..complete();
    unlinkFailsOnce = {};
  });

  tearDown(() => positions.close());

  Dive recentDive(String id, {GeoPoint? exit}) => Dive(
    id: id,
    dateTime: now.subtract(const Duration(hours: 2)),
    entryTime: now.subtract(const Duration(hours: 2)),
    runtime: const Duration(minutes: 50),
    exitLocation: exit,
  );

  DownloadSiteLinker linker({bool phoneAvailable = true}) => DownloadSiteLinker(
    settings: () => settings,
    settingsFor: (diverId) async =>
        settingsOf.containsKey(diverId) ? settingsOf[diverId] : settings,
    settingsLoaded: () => settingsLoaded.future,
    assignerFor: (radius, fix) {
      fixesGiven.add(fix);
      return DownloadSiteAssigner(
        loadDive: (id) async => dives[id],
        loadSites: (diverId) async {
          sitesReadFor.add(diverId);
          return [reef];
        },
        setSite: (id, siteId, {required expectedSiteId}) async {
          if (siteId == null && unlinkFailsOnce.remove(id)) {
            throw StateError('database is locked');
          }
          if (dives[id]?.site?.id != expectedSiteId) return false;
          dives[id] = siteId == null
              ? dives[id]!.copyWith(clearSite: true)
              : dives[id]!.copyWith(site: reef);
          return true;
        },
        radiusMeters: radius,
        phoneFix: fix,
      );
    },
    recordPhonePoints: recorded.add,
    phoneAvailable: phoneAvailable,
    captureFactory: () {
      capturesMade++;
      return DownloadPhoneFixCapture(
        wallClockNow: () => now,
        openStream: () async => positions.stream,
      );
    },
    changeLog: <T>(label, operationId, body) {
      changeLogLabels.add(label);
      return body();
    },
    undoOperation: (operationId, diveIds) async {
      operationsUndone.add((operationId, diveIds));
      if (!operationReverts) return;
      // As the change log would: those dives back without their site.
      for (final id in diveIds) {
        dives[id] = dives[id]!.copyWith(clearSite: true);
      }
    },
  );

  UnifiedImportResult resultOf(
    List<String> ids, {
    List<DiverImportOutcome> outcomes = const [],
    String? newest = 'd1',
  }) => UnifiedImportResult(
    importedCounts: const {},
    consolidatedCount: 0,
    skippedCount: 0,
    importedDiveIds: ids,
    newestDownloadedDiveId: newest,
    diverOutcomes: outcomes,
  );

  test('starts the phone capture once', () async {
    final l = linker();
    await Future.wait([l.start(), l.start()]);
    await l.start();
    expect(capturesMade, 1);
  });

  test('does not start the capture when it has nothing to do', () async {
    await linker(phoneAvailable: false).start();
    settings = (enabled: false, usePhone: true, radiusMeters: 100);
    await linker().start();
    settings = (enabled: true, usePhone: false, radiusMeters: 100);
    await linker().start();
    expect(capturesMade, 0);
  });

  test('waits for the saved settings before it asks the phone', () async {
    // Until the load lands, the defaults stand in, with both switches on.
    settingsLoaded = Completer<void>();
    final starting = linker().start();
    await Future<void>.delayed(Duration.zero);
    expect(capturesMade, 0);

    settings = (enabled: true, usePhone: false, radiusMeters: 100);
    settingsLoaded.complete();
    await starting;

    expect(capturesMade, 0);
  });

  test('leaves the phone alone when the settings cannot be read', () async {
    settingsLoaded = Completer<void>()..completeError(StateError('locked'));
    await linker().start();
    expect(capturesMade, 0);
  });

  test('does not start the capture once the wizard is gone', () async {
    settingsLoaded = Completer<void>();
    final l = linker();
    final starting = l.start();
    await l.dispose();
    settingsLoaded.complete();
    await starting;
    expect(capturesMade, 0);
  });

  test('links with the best phone fix seen during the download', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    await Future<void>.delayed(Duration.zero);
    positions.add(
      PhoneFix(point: origin, accuracyMeters: 40, takenAtWallClock: now),
    );
    positions.add(
      PhoneFix(point: north(5), accuracyMeters: 12, takenAtWallClock: now),
    );
    await Future<void>.delayed(Duration.zero);

    final result = await l.link(resultOf(['d1']), activeDiverId: 'me');

    expect(fixesGiven.single?.accuracyMeters, 12);
    expect(result.linked.single.siteId, 'reef');
    expect(result.linked.single.source, AutoSitePointSource.phone);
    expect(changeLogLabels, ['auto_site_link']);
    expect(sitesReadFor, ['me']);
  });

  PhoneFix fixAt(GeoPoint point, double accuracy) =>
      PhoneFix(point: point, accuracyMeters: accuracy, takenAtWallClock: now);

  test('keeps the fix of the download when the diver walks away', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    positions.add(fixAt(north(5), 14));
    await Future<void>.delayed(Duration.zero);

    l.downloadEnded();
    // The car park, while the dives are reviewed.
    positions.add(fixAt(north(-200), 9));
    await Future<void>.delayed(Duration.zero);
    final result = await l.link(resultOf(['d1']));

    expect(fixesGiven.single?.point, north(5));
    expect(result.linked.single.siteId, 'reef');
  });

  test('a download that ends before the settings load still settles for the '
      'first usable fix', () async {
    settingsLoaded = Completer<void>();
    dives['d1'] = recentDive('d1');
    final l = linker();
    final starting = l.start();
    l.downloadEnded();
    settingsLoaded.complete();
    await starting;

    positions.add(fixAt(north(5), 60));
    positions.add(fixAt(north(-200), 9));
    await Future<void>.delayed(Duration.zero);
    await l.link(resultOf(['d1']));

    expect(fixesGiven.single?.point, north(5));
  });

  test('a download tried again forgets where the first one ran', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    positions.add(fixAt(north(5), 8));
    await Future<void>.delayed(Duration.zero);
    l.downloadEnded();

    // The diver moved on before the second try.
    await l.start();
    positions.add(fixAt(north(3000), 60));
    positions.add(fixAt(north(3010), 12));
    await Future<void>.delayed(Duration.zero);
    l.downloadEnded();
    final result = await l.link(resultOf(['d1']));

    expect(capturesMade, 1);
    expect(fixesGiven.single?.point, north(3010));
    expect(result.linked, isEmpty);
  });

  test('a second try without a position links from none', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    positions.add(fixAt(north(5), 8));
    await Future<void>.delayed(Duration.zero);
    l.downloadEnded();
    await l.start();
    l.downloadEnded();

    final result = await l.link(resultOf(['d1']));

    expect(fixesGiven.single, isNull);
    expect(result.isEmpty, isTrue);
  });

  test(
    'gives the assigner no phone fix when the phone switch is off',
    () async {
      settings = (enabled: true, usePhone: false, radiusMeters: 100);
      dives['d1'] = recentDive('d1', exit: origin);

      final result = await linker().link(resultOf(['d1']));

      expect(fixesGiven.single, isNull);
      expect(result.linked.single.source, AutoSitePointSource.diveComputer);
    },
  );

  test('links nothing when the switch is off', () async {
    settings = (enabled: false, usePhone: true, radiusMeters: 100);
    dives['d1'] = recentDive('d1', exit: origin);

    final result = await linker().link(resultOf(['d1']));

    expect(result.isEmpty, isTrue);
    expect(fixesGiven, isEmpty);
    expect(dives['d1']!.site, isNull);
  });

  test('matches a download sent to other profiles against theirs', () async {
    dives['a'] = recentDive('a', exit: origin);
    dives['b'] = recentDive('b', exit: origin);

    await linker().link(
      resultOf(
        const [],
        outcomes: const [
          DiverImportOutcome(
            diverId: 'other',
            name: 'Other',
            isNew: false,
            isActive: false,
            diveIds: ['a', 'b'],
          ),
        ],
      ),
      activeDiverId: 'me',
    );

    expect(sitesReadFor, ['other']);
    expect(dives['a']!.site?.id, 'reef');
  });

  // A download can write dives to the active profile and to others at once.
  group("goes by each profile's own settings", () {
    UnifiedImportResult toBoth({String? newest}) => resultOf(
      ['mine'],
      newest: newest,
      outcomes: const [
        DiverImportOutcome(
          diverId: 'other',
          name: 'Other',
          isNew: false,
          isActive: false,
          diveIds: ['theirs'],
        ),
      ],
    );

    setUp(() {
      dives['mine'] = recentDive('mine', exit: origin);
      dives['theirs'] = recentDive('theirs', exit: origin);
    });

    test('leaves out a profile that turned the link off', () async {
      settingsOf['other'] = (enabled: false, usePhone: true, radiusMeters: 100);

      final result = await linker().link(toBoth(), activeDiverId: 'me');

      expect(result.linked.map((e) => e.diveId), ['mine']);
      expect(dives['theirs']!.site, isNull);
    });

    test('links for a profile that has it on while the active one has it '
        'off', () async {
      settings = (enabled: false, usePhone: true, radiusMeters: 100);
      settingsOf['other'] = (enabled: true, usePhone: true, radiusMeters: 100);

      final result = await linker().link(toBoth(), activeDiverId: 'me');

      expect(result.linked.map((e) => e.diveId), ['theirs']);
      expect(dives['mine']!.site, isNull);
      expect(changeLogLabels, hasLength(1));
    });

    test('measures with its sensitivity', () async {
      // The reef lies 30 m away.
      settingsOf['other'] = (enabled: true, usePhone: true, radiusMeters: 20);

      final result = await linker().link(toBoth(), activeDiverId: 'me');

      expect(result.linked.map((e) => e.diveId), ['mine']);
    });

    test('keeps the phone from a profile that turned it off', () async {
      dives['theirs'] = recentDive('theirs');
      settingsOf['other'] = (enabled: true, usePhone: false, radiusMeters: 100);
      final l = linker();
      await l.start();
      positions.add(
        PhoneFix(point: north(5), accuracyMeters: 12, takenAtWallClock: now),
      );
      await Future<void>.delayed(Duration.zero);

      final result = await l.link(
        toBoth(newest: 'theirs'),
        activeDiverId: 'me',
      );

      expect(result.linked.map((e) => e.diveId), ['mine']);
      expect(result.phonePoints, isEmpty);
    });

    test('leaves one whose settings cannot be read for the review', () async {
      settingsOf['other'] = null;

      final result = await linker().link(toBoth(), activeDiverId: 'me');

      expect(result.linked.map((e) => e.diveId), ['mine']);
    });

    test('undoes what it linked for both in one go', () async {
      settingsOf['other'] = (enabled: true, usePhone: true, radiusMeters: 50);
      final l = linker();
      final result = await l.link(toBoth(), activeDiverId: 'me');
      expect(result.linked.map((e) => e.diveId), ['mine', 'theirs']);
      expect(changeLogLabels, hasLength(1));

      await l.undo(result.linked);

      expect(operationsUndone.single.$2, {'mine', 'theirs'});
      expect(dives['mine']!.site, isNull);
      expect(dives['theirs']!.site, isNull);
    });
  });

  test('gives the phone to no dive when the newest was not new', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    positions.add(
      PhoneFix(point: north(5), accuracyMeters: 12, takenAtWallClock: now),
    );
    await Future<void>.delayed(Duration.zero);

    final result = await l.link(resultOf(['d1'], newest: null));

    expect(result.isEmpty, isTrue);
    expect(dives['d1']!.site, isNull);
  });

  test('records the phone points with no own site near', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    await Future<void>.delayed(Duration.zero);
    final far = north(3000);
    positions.add(
      PhoneFix(point: far, accuracyMeters: 8, takenAtWallClock: now),
    );
    await Future<void>.delayed(Duration.zero);

    final result = await l.link(resultOf(['d1']));

    expect(result.linked, isEmpty);
    expect(recorded, [
      {'d1': far},
    ]);
  });

  test('skips the work for an import that wrote no new dive', () async {
    final result = await linker().link(resultOf(const []));
    expect(result.isEmpty, isTrue);
    expect(fixesGiven, isEmpty);
  });

  test('undo reverts the link operation for its dives', () async {
    dives['d1'] = recentDive('d1', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1']));

    await l.undo(result.linked);

    expect(operationsUndone.single.$2, {'d1'});
    expect(dives['d1']!.site, isNull);
    // The revert did it all; no unlink of its own was needed.
    expect(changeLogLabels, ['auto_site_link']);
  });

  test('undo unlinks itself what the revert left linked', () async {
    // A log with nothing filed under the link reverts nothing.
    operationReverts = false;
    dives['d1'] = recentDive('d1', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1']));

    await l.undo(result.linked);

    expect(dives['d1']!.site, isNull);
    expect(changeLogLabels, ['auto_site_link', 'undo_auto_site_link']);
  });

  test('undo leaves a dive the diver gave another site', () async {
    const jetty = DiveSite(id: 'jetty', name: 'Jetty');
    dives['d1'] = recentDive('d1', exit: origin);
    dives['d2'] = recentDive('d2', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1', 'd2']));
    dives['d1'] = dives['d1']!.copyWith(site: jetty);

    await l.undo(result.linked);

    expect(operationsUndone.single.$2, {'d2'});
    expect(dives['d1']!.site?.id, 'jetty');
    expect(dives['d2']!.site, isNull);
  });

  test('undo writes nothing when every dive was changed since', () async {
    dives['d1'] = recentDive('d1', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1']));
    dives.remove('d1');

    await l.undo(result.linked);

    expect(operationsUndone, isEmpty);
    expect(changeLogLabels, ['auto_site_link']);
  });

  test('undo hands a phone-placed dive back to the site review', () async {
    dives['d1'] = recentDive('d1');
    final l = linker();
    await l.start();
    await Future<void>.delayed(Duration.zero);
    positions.add(
      PhoneFix(point: north(20), accuracyMeters: 9, takenAtWallClock: now),
    );
    await Future<void>.delayed(Duration.zero);
    final result = await l.link(resultOf(['d1']));
    expect(result.linked.single.source, AutoSitePointSource.phone);
    expect(recorded, isEmpty);

    await l.undo(result.linked);

    expect(recorded, [
      {'d1': north(20)},
    ]);
  });

  test('an undo that fails part way still hands the phone-placed dive to the '
      'review', () async {
    operationReverts = false;
    unlinkFailsOnce = {'d2'};
    dives['d1'] = recentDive('d1');
    dives['d2'] = recentDive('d2', exit: origin);
    final l = linker();
    await l.start();
    positions.add(fixAt(north(20), 9));
    await Future<void>.delayed(Duration.zero);
    final result = await l.link(resultOf(['d1', 'd2']));
    expect(result.linked, hasLength(2));

    await expectLater(l.undo(result.linked), throwsStateError);
    expect(dives['d1']!.site, isNull);
    expect(dives['d2']!.site?.id, 'reef');

    // The second try sees only d2 as still linked.
    await l.undo(result.linked);

    expect(dives['d2']!.site, isNull);
    expect(recorded, [
      {'d1': north(20)},
    ]);
  });

  test('undo before any link does nothing', () async {
    await linker().undo(const []);
    expect(operationsUndone, isEmpty);
  });

  test('never throws when the sites cannot be reached', () async {
    final failing = DownloadSiteLinker(
      settings: () => settings,
      settingsFor: (_) async => settings,
      settingsLoaded: () async {},
      assignerFor: (_, _) => throw StateError('disposed'),
      recordPhonePoints: recorded.add,
    );
    final result = await failing.link(resultOf(['d1']));
    expect(result.isEmpty, isTrue);
  });
}
