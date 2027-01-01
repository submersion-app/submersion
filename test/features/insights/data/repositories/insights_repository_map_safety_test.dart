import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;

  setUp(() async {
    final db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);

  group('getMapIncidents', () {
    test('a report is placed at its dive\'s site', () async {
      final site = await seed.site(name: 'Salt Pier', lat: 12.08, lon: -68.28);
      final dive = await seed.dive(siteId: site);
      final id = await seed.incident(
        diveId: dive,
        at: day(2),
        category: 'gasSupply',
        severity: 'serious',
      );

      final incident = (await repository.getMapIncidents()).single;
      expect(incident.id, id);
      expect(incident.occurredAt, day(2));
      expect(incident.category, IncidentCategory.gasSupply);
      expect(incident.severity, IncidentSeverity.serious);
      expect(incident.diveId, dive);
      expect(incident.siteId, site);
      expect(incident.siteName, 'Salt Pier');
      expect(incident.position, const LatLng(12.08, -68.28));
    });

    test('a report with no dive, or whose dive has no usable site, has no '
        'position', () async {
      final offMap = await seed.site(lat: null, lon: null);
      await seed.incident();
      await seed.incident(diveId: await seed.dive(siteId: null));
      await seed.incident(diveId: await seed.dive(siteId: offMap));

      final incidents = await repository.getMapIncidents();
      expect(incidents, hasLength(3));
      expect(incidents.every((i) => i.position == null), isTrue);
      expect(groupIncidentSites(incidents).unplaced, 3);
    });

    test('another diver\'s report is not read and an unowned one is', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final mine = await seed.incident(diverId: me);
      final unowned = await seed.incident();
      await seed.incident(diverId: other);

      final ids = (await repository.getMapIncidents(
        diverId: me,
      )).map((i) => i.id).toSet();
      expect(ids, {mine, unowned});
    });

    test('reports come back newest first', () async {
      final old = await seed.incident(at: day(1));
      final recent = await seed.incident(at: day(9));
      expect((await repository.getMapIncidents()).map((i) => i.id), [
        recent,
        old,
      ]);
    });

    test('under a filter only reports whose dive is in scope are '
        'read', () async {
      final site = await seed.site();
      final inScope = await seed.dive(siteId: site, at: day(5), maxDepth: 30);
      final outOfScope = await seed.dive(
        siteId: site,
        at: day(6),
        maxDepth: 10,
      );
      final kept = await seed.incident(diveId: inScope);
      await seed.incident(diveId: outOfScope);
      await seed.incident();

      final result = await repository.getMapIncidents(
        filter: const DiveFilterState(minDepth: 20),
      );
      expect(result.map((i) => i.id), [kept]);
    });

    test('with no filter a report on a dive excluded from statistics is '
        'still read', () async {
      final site = await seed.site();
      final dive = await seed.dive(siteId: site, excluded: true);
      final id = await seed.incident(diveId: dive);
      final incident = (await repository.getMapIncidents()).single;
      expect(incident.id, id);
      expect(incident.position, isNotNull);
    });

    test('the narrative, factors and lessons are never selected', () {
      final source = File(
        p.join(
          'lib',
          'features',
          'insights',
          'data',
          'repositories',
          'insights_repository_map_safety.dart',
        ),
      ).readAsStringSync();
      for (final column in [
        'narrative',
        'contributing_factors',
        'lessons_learned',
        'i.*',
      ]) {
        expect(source.contains(column), isFalse, reason: column);
      }
    });
  });

  group('getMapSafetyFindings', () {
    /// A reviewed dive at [siteId] with a profile.
    Future<String> reviewed(
      String? siteId, {
      String? diverId,
      DateTime? at,
    }) async {
      final dive = await seed.dive(siteId: siteId, diverId: diverId, at: at);
      await seed.profile(dive);
      await seed.review(dive);
      return dive;
    }

    test('a finding counts on a reviewed dive in scope', () async {
      final site = await seed.site(name: 'Karpata', lat: 12.2, lon: -68.35);
      final dive = await reviewed(site);
      await seed.finding(dive, rule: 'rapidAscent', severity: 'caution');
      await seed.finding(dive, rule: 'rapidAscent', severity: 'caution');
      await seed.finding(dive, rule: 'gasSharing', severity: 'significant');

      final result = await repository.getMapSafetyFindings();
      final s = result.sites.single;
      expect(s.siteId, site);
      expect(s.name, 'Karpata');
      expect(s.position, const LatLng(12.2, -68.35));
      expect(s.total(includeInfo: false), 3);
      expect(s.dives, 1);
      expect(s.divesAboveInfo, 1);
      expect(s.worst(includeInfo: false), SafetySeverity.significant);
      expect(s.byRule({'rapidAscent', 'gasSharing'}, includeInfo: false), [
        ('rapidAscent', 2),
        ('gasSharing', 1),
      ]);
      expect(result.unplacedDives, 0);
      expect(result.unreviewedDives, 0);
    });

    test('a dismissed finding, one of a disabled rule and one on a dive '
        'with no review are not counted', () async {
      final site = await seed.site();
      final dive = await reviewed(site);
      await seed.finding(dive, rule: 'rapidAscent');
      await seed.finding(dive, rule: 'rapidAscent', dismissed: true);
      await seed.finding(dive, rule: 'sawtoothProfile');
      final unreviewed = await seed.dive(siteId: site);
      await seed.finding(unreviewed, rule: 'rapidAscent');

      final result = await repository.getMapSafetyFindings(
        disabledRules: {'sawtoothProfile'},
      );
      expect(result.sites.single.total(includeInfo: true), 1);
      expect(result.sites.single.dives, 1);
    });

    test('a finding of an unknown rule is counted', () async {
      final site = await seed.site();
      final dive = await reviewed(site);
      await seed.finding(dive, rule: 'ruleFromANewerBuild');

      final s = (await repository.getMapSafetyFindings()).sites.single;
      expect(s.total(includeInfo: false), 1);
      expect(s.byRule({'rapidAscent'}, includeInfo: false), [(null, 1)]);
    });

    test('an unknown severity text is read as info', () async {
      final site = await seed.site();
      final dive = await reviewed(site);
      await seed.finding(dive, severity: 'severityFromANewerBuild');

      final s = (await repository.getMapSafetyFindings()).sites.single;
      expect(s.total(includeInfo: true), 1);
      expect(s.worst(includeInfo: true), SafetySeverity.info);
    });

    test('counts sum to the dive list badge', () async {
      final site = await seed.site();
      final dive = await reviewed(site);
      await seed.finding(dive, rule: 'rapidAscent', severity: 'info');
      await seed.finding(dive, rule: 'gasSharing', severity: 'caution');
      await seed.finding(dive, rule: 'sawtoothProfile');
      await seed.finding(dive, rule: 'futureRule');
      await seed.finding(dive, rule: 'gasSharing', dismissed: true);
      const disabled = {'sawtoothProfile'};

      final badge = (await DiveRepository().getDiveSummaries(
        disabledSafetyRules: disabled,
      )).single.safetyFindingCount;
      final s = (await repository.getMapSafetyFindings(
        disabledRules: disabled,
      )).sites.single;
      expect(s.total(includeInfo: true), badge);
      expect(badge, 3);
    });

    test('dive counts are distinct dives, with and without info', () async {
      final site = await seed.site();
      final a = await reviewed(site);
      final b = await reviewed(site);
      await seed.finding(a, severity: 'info');
      await seed.finding(a, severity: 'info');
      await seed.finding(b, severity: 'caution');
      await seed.finding(b, severity: 'significant');

      final s = (await repository.getMapSafetyFindings()).sites.single;
      expect(s.dives, 2);
      expect(s.divesAboveInfo, 1);
      expect(s.diveCount(includeInfo: false), 1);
    });

    test('findings on a dive with no site, or one off the map, are counted '
        'as unplaced', () async {
      final offMap = await seed.site(lat: 95, lon: 10);
      final none = await reviewed(null);
      final bad = await reviewed(offMap);
      await seed.finding(none, severity: 'info');
      await seed.finding(bad, severity: 'caution');

      final result = await repository.getMapSafetyFindings();
      expect(result.sites, isEmpty);
      expect(result.unplacedDives, 2);
      expect(result.unplacedDivesAboveInfo, 1);
    });

    test('unreviewed counts only dives with a profile and no review', () async {
      final site = await seed.site();
      await reviewed(site);
      final withProfile = await seed.dive(siteId: site);
      await seed.profile(withProfile);
      // Hand-logged: no profile, so it can never be reviewed.
      await seed.dive(siteId: site);
      // One sample has no ascent to look at: the review writes no marker
      // for it, so it must not be counted as waiting for one.
      await seed.profile(await seed.dive(siteId: site), samples: 1);

      expect((await repository.getMapSafetyFindings()).unreviewedDives, 1);
    });

    test('a file import with samples and no primary series counts as '
        'unreviewed: the review analyses it all the same', () async {
      final site = await seed.site();
      final imported = await seed.dive(siteId: site);
      await seed.profile(imported, samples: 40, primary: false);
      // A single sample stays out, primary or not.
      await seed.profile(
        await seed.dive(siteId: site),
        samples: 1,
        primary: false,
      );

      expect((await repository.getMapSafetyFindings()).unreviewedDives, 1);
    });

    test('a dive the review has no recording to analyse is not counted: a '
        'primary source with no samples beside two recordings made at '
        'once', () async {
      final site = await seed.site();
      final dive = await seed.dive(siteId: site);
      final a = await seed.computer();
      final b = await seed.computer();
      await seed.source(dive, primary: true);
      final first = await seed.source(dive, computerId: a);
      final second = await seed.source(dive, computerId: b);
      await seed.profile(dive, samples: 40, sourceId: first, computerId: a);
      await seed.profile(
        dive,
        samples: 40,
        sourceId: second,
        computerId: b,
        start: 5,
        end: 65,
      );

      // The review writes no marker for it, so a sweep never clears it.
      expect((await repository.getMapSafetyFindings()).unreviewedDives, 0);
    });

    test('a dive with several sources that the review can analyse is '
        'counted', () async {
      final site = await seed.site();
      final a = await seed.computer();
      final b = await seed.computer();

      // Two computers at once, one of them the primary: its own samples
      // are the dive.
      final twoComputers = await seed.dive(siteId: site);
      final primary = await seed.source(
        twoComputers,
        computerId: a,
        primary: true,
      );
      final backup = await seed.source(twoComputers, computerId: b);
      await seed.profile(twoComputers, sourceId: primary, computerId: a);
      await seed.profile(twoComputers, sourceId: backup, computerId: b);

      // A primary with no samples beside one recording: that recording
      // is the whole profile.
      final oneRecording = await seed.dive(siteId: site);
      await seed.source(oneRecording, primary: true);
      final only = await seed.source(oneRecording, computerId: a);
      await seed.profile(oneRecording, sourceId: only, computerId: a);

      // A primary with no samples beside two recordings that follow one
      // another: the halves of a combined dive.
      final combined = await seed.dive(siteId: site);
      await seed.source(combined, primary: true);
      final firstHalf = await seed.source(combined, computerId: a);
      final secondHalf = await seed.source(combined, computerId: b);
      await seed.profile(combined, sourceId: firstHalf, computerId: a);
      await seed.profile(
        combined,
        sourceId: secondHalf,
        computerId: b,
        start: 60,
        end: 120,
      );

      expect((await repository.getMapSafetyFindings()).unreviewedDives, 3);
    });

    test('the filter and the diver narrow every figure', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final site = await seed.site();
      final mine = await reviewed(site, diverId: me, at: day(3));
      final theirs = await reviewed(site, diverId: other, at: day(3));
      final old = await reviewed(site, diverId: me, at: DateTime.utc(2020));
      await seed.finding(mine);
      await seed.finding(theirs);
      await seed.finding(old);
      final pending = await seed.dive(siteId: site, diverId: me, at: day(4));
      await seed.profile(pending);
      final oldPending = await seed.dive(
        siteId: site,
        diverId: me,
        at: DateTime.utc(2020, 2),
      );
      await seed.profile(oldPending);

      final all = await repository.getMapSafetyFindings(diverId: me);
      expect(all.sites.single.total(includeInfo: false), 2);
      expect(all.unreviewedDives, 2);

      final recent = await repository.getMapSafetyFindings(
        diverId: me,
        filter: DiveFilterState(startDate: DateTime.utc(2025)),
      );
      expect(recent.sites.single.total(includeInfo: false), 1);
      expect(recent.unreviewedDives, 1);
    });

    test('a planned dive\'s findings are out of scope', () async {
      final site = await seed.site();
      final dive = await seed.dive(siteId: site, planned: true);
      await seed.review(dive);
      await seed.finding(dive);
      expect((await repository.getMapSafetyFindings()).sites, isEmpty);
    });
  });

  group('getMapFindingDiveIds', () {
    test('returns exactly the dives counted, for both settings of the '
        'switch', () async {
      final site = await seed.site();
      final elsewhere = await seed.site(lat: 20, lon: 30);
      Future<String> dive(String siteId, DateTime at) async {
        final id = await seed.dive(siteId: siteId, at: at);
        await seed.review(id);
        return id;
      }

      final info = await dive(site, day(1));
      final caution = await dive(site, day(2));
      final disabledOnly = await dive(site, day(3));
      final other = await dive(elsewhere, day(4));
      await seed.finding(info, severity: 'info');
      await seed.finding(caution, severity: 'caution');
      await seed.finding(caution, severity: 'caution');
      await seed.finding(disabledOnly, rule: 'sawtoothProfile');
      await seed.finding(other);
      const disabled = {'sawtoothProfile'};

      expect(
        await repository.getMapFindingDiveIds(
          siteId: site,
          disabledRules: disabled,
        ),
        [caution],
      );
      expect(
        await repository.getMapFindingDiveIds(
          siteId: site,
          disabledRules: disabled,
          includeInfo: true,
        ),
        [caution, info],
      );
    });
  });
}
