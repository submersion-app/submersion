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
  late List<PhoneFix?> fixesGiven;
  late List<String> operationsUndone;
  late bool operationUndoWhole;

  setUp(() {
    dives = {};
    sitesReadFor = [];
    changeLogLabels = [];
    recorded = [];
    positions = StreamController<PhoneFix>.broadcast();
    capturesMade = 0;
    settings = (enabled: true, usePhone: true, radiusMeters: 100);
    fixesGiven = [];
    operationsUndone = [];
    operationUndoWhole = true;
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
    assignerFor: (radius, fix) {
      fixesGiven.add(fix);
      return DownloadSiteAssigner(
        loadDive: (id) async => dives[id],
        loadSites: (diverId) async {
          sitesReadFor.add(diverId);
          return [reef];
        },
        setSite: (id, siteId) async {
          dives[id] = siteId == null
              ? dives[id]!.copyWith(clearSite: true)
              : dives[id]!.copyWith(site: reef);
        },
        radiusMeters: radius,
        phoneFix: fix,
      );
    },
    recordPhonePoints: recorded.add,
    phoneAvailable: phoneAvailable,
    captureFactory: () {
      capturesMade++;
      return DownloadPhoneFixCapture(openStream: () async => positions.stream);
    },
    changeLog: <T>(label, operationId, body) {
      changeLogLabels.add(label);
      return body();
    },
    undoOperation: (operationId) async {
      operationsUndone.add(operationId);
      if (operationUndoWhole) {
        // As the change log would: every dive back without its site.
        for (final id in dives.keys.toList()) {
          dives[id] = dives[id]!.copyWith(clearSite: true);
        }
      }
      return operationUndoWhole;
    },
  );

  UnifiedImportResult resultOf(
    List<String> ids, {
    List<DiverImportOutcome> outcomes = const [],
  }) => UnifiedImportResult(
    importedCounts: const {},
    consolidatedCount: 0,
    skippedCount: 0,
    importedDiveIds: ids,
    diverOutcomes: outcomes,
  );

  test('starts the phone capture when the wizard opens', () {
    linker().start();
    expect(capturesMade, 1);
  });

  test('does not start the capture when it has nothing to do', () {
    linker(phoneAvailable: false).start();
    settings = (enabled: false, usePhone: true, radiusMeters: 100);
    linker().start();
    settings = (enabled: true, usePhone: false, radiusMeters: 100);
    linker().start();
    expect(capturesMade, 0);
  });

  test('links with the best phone fix seen during the download', () async {
    dives['d1'] = recentDive('d1');
    final l = linker()..start();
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

  test('records the phone points with no own site near', () async {
    dives['d1'] = recentDive('d1');
    final l = linker()..start();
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

  test('undo reverts the link operation as a whole', () async {
    dives['d1'] = recentDive('d1', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1']));

    await l.undo(result.linked);

    expect(operationsUndone, hasLength(1));
    expect(dives['d1']!.site, isNull);
    // The revert did it all; no unlink of its own was needed.
    expect(changeLogLabels, ['auto_site_link']);
  });

  test('undo unlinks itself where the revert fell short', () async {
    operationUndoWhole = false;
    dives['d1'] = recentDive('d1', exit: origin);
    final l = linker();
    final result = await l.link(resultOf(['d1']));

    await l.undo(result.linked);

    expect(dives['d1']!.site, isNull);
    expect(changeLogLabels, ['auto_site_link', 'undo_auto_site_link']);
  });

  test('undo hands a phone-placed dive back to the site review', () async {
    dives['d1'] = recentDive('d1');
    final l = linker()..start();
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

  test('undo before any link does nothing', () async {
    await linker().undo(const []);
    expect(operationsUndone, isEmpty);
  });

  test('never throws when the sites cannot be reached', () async {
    final failing = DownloadSiteLinker(
      settings: () => settings,
      assignerFor: (_, _) => throw StateError('disposed'),
      recordPhonePoints: recorded.add,
    );
    final result = await failing.link(resultOf(['d1']));
    expect(result.isEmpty, isTrue);
  });
}
