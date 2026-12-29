import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/documents/dive_document.dart';
import 'package:submersion/features/agent_access/data/documents/dive_summary_document.dart';
import 'package:submersion/features/agent_access/data/documents/media_document.dart';
import 'package:submersion/features/agent_access/data/records/record_entity.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_lab/domain/entities/dive_scenario.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_intervention.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

void main() {
  final taken = DateTime.utc(2024, 5, 1, 10);

  Dive dive() => Dive(
    id: 'd1',
    diverId: 'A',
    dateTime: taken,
    maxDepth: 30.5,
    bottomTime: const Duration(minutes: 45),
    waterTemp: 24,
    tanks: const [
      DiveTank(
        id: 't1',
        volume: 12,
        workingPressure: 232,
        startPressure: 200,
        endPressure: 50,
        gasMix: GasMix(o2: 32),
        role: TankRole.backGas,
      ),
      DiveTank(id: 't2', gasMix: GasMix(o2: 50), role: TankRole.deco),
    ],
    profile: [
      for (var i = 0; i < 1200; i++)
        DiveProfilePoint(timestamp: i * 2, depth: i.toDouble() / 100),
    ],
  );

  MediaItem signature() => MediaItem(
    id: 'm1',
    diveId: 'd1',
    mediaType: MediaType.instructorSignature,
    takenAt: taken,
    createdAt: taken,
    updatedAt: taken,
    sourceType: MediaSourceType.localFile,
    localPath: '/photos/sig.png',
    imageData: Uint8List.fromList([9, 8, 7, 6, 5]),
  );

  group('diveDocument', () {
    test(
      'always emits metric unit-named keys and ISO dates without toLocal',
      () {
        final doc = diveDocument(dive());
        expect(doc['id'], 'd1');
        expect(doc['diver_id'], 'A');
        expect(doc['date_time'], '2024-05-01T10:00:00.000Z');
        expect(doc['max_depth_m'], 30.5);
        expect(doc['bottom_time_s'], 2700);
        expect(doc['water_temp_c'], 24.0);
        expect(doc.keys, isNot(contains('maxDepth')));
        expect(doc.keys, isNot(contains('waterTemp')));
        expect(doc['site'], isNull);
        expect(doc['trip'], isNull);
      },
    );

    test('profile is paged by offset and limit', () {
      final p = diveProfileDocument(dive().profile, 0, kProfileDefaultLimit);
      expect(p['total'], 1200);
      expect(p['offset'], 0);
      expect(p['limit'], 500);
      final samples = p['samples'] as List;
      expect(samples, hasLength(500));
      expect((samples.first as Map)['t_s'], 0);
      expect((samples.first as Map)['depth_m'], 0.0);
      final tail = diveProfileDocument(dive().profile, 1000, 500);
      expect((tail['samples'] as List), hasLength(200));
    });

    test('runtime_s is the measured runtime, as a dive summary reports', () {
      final stamped = dive().copyWith(
        profile: const [],
        entryTime: taken,
        exitTime: taken.add(const Duration(minutes: 40)),
      );
      expect(diveDocument(stamped)['runtime_s'], 2400);
      expect(
        diveDocument(stamped)['runtime_s'],
        diveSummaryDocument(DiveSummary.fromDive(stamped))['runtime_s'],
      );
      final logged = dive().copyWith(profile: const []);
      expect(diveDocument(logged)['runtime_s'], isNull);
      expect(diveDocument(logged)['bottom_time_s'], 45 * 60);
    });

    test('a draft says it is one, in both documents (#637)', () {
      final draft = dive().copyWith(isDraft: true);
      expect(diveDocument(draft)['is_draft'], isTrue);
      expect(
        diveSummaryDocument(DiveSummary.fromDive(draft))['is_draft'],
        isTrue,
      );
      expect(diveDocument(dive())['is_draft'], isFalse);
    });

    test('child blocks stay out of the base document', () {
      final bare = diveDocument(dive());
      for (final block in [
        'tanks',
        'buddies',
        'tags',
        'types',
        'weights',
        'sightings',
        'media',
        'profile',
      ]) {
        expect(bare.containsKey(block), isFalse, reason: block);
      }
    });

    test('a tank names the fill card it was filled from', () {
      final doc = diveTankDocument(
        const DiveTank(id: 't', fillCardId: 'card', fillCardFills: 2),
      );
      expect(doc['fill_card_id'], 'card');
      expect(doc['fill_card_fills'], 2);
    });

    test('tanks are metric with gas fractions', () {
      final tanks = [for (final t in dive().tanks) diveTankDocument(t)];
      expect(tanks, hasLength(2));
      expect(tanks.first['start_pressure_bar'], 200.0);
      expect(tanks.first['volume_l'], 12.0);
      expect(tanks.first['o2_fraction'], closeTo(0.32, 1e-9));
      expect(tanks.first['he_fraction'], 0.0);
      expect(tanks.first['role'], 'backGas');
      expect(tanks.last['role'], 'deco');
      expect(tanks.first.containsKey('dive_id'), isFalse);
      expect(
        diveTankDocument(dive().tanks.first, diveId: 'd1')['dive_id'],
        'd1',
      );
    });

    test('the media document carries tripId (issue #1746)', () {
      expect(
        mediaDocument(signature().copyWith(tripId: 't1'))['trip_id'],
        't1',
      );
    });

    // Issue #5272: a photo can be on several records; dive_id stays its
    // first dive.
    test('the media document lists every record the photo is on', () {
      final m = mediaDocument(
        signature().copyWith(
          owners: const MediaOwners([
            MediaOwnerRef(MediaOwnerKind.dive, 'd1'),
            MediaOwnerRef(MediaOwnerKind.site, 's1'),
            MediaOwnerRef(MediaOwnerKind.dive, 'd2'),
          ]),
        ),
      );
      expect(m['owners'], [
        {'kind': 'dive', 'id': 'd1'},
        {'kind': 'site', 'id': 's1'},
        {'kind': 'dive', 'id': 'd2'},
      ]);
      expect(m['dive_id'], 'd1');
    });

    test('media documents never carry imageData', () {
      final m = mediaDocument(signature());
      expect(m.keys, isNot(contains('imageData')));
      expect(m.keys, isNot(contains('image_data')));
      // The spec keeps file paths from an agent: a path names the diver's
      // own disk layout and is no use to a write.
      for (final key in const ['file_path', 'local_path', 'thumbnail_path']) {
        expect(m.keys, isNot(contains(key)), reason: key);
      }
      expect(m['source_type'], 'localFile');
      // taken_at is stored as a wall clock, so it takes the wall-clock key.
      expect(m['captured_time'], '2024-05-01T10:00:00.000Z');
      expect(m.containsKey('captured_at'), isFalse);
      expect(m.toString(), isNot(contains('[9, 8, 7, 6, 5]')));
    });

    test('site, trip, centre and weights are mapped', () {
      final linked = Dive(
        id: 'd2',
        dateTime: taken,
        tripId: 'trip-1',
        site: const DiveSite(
          id: 'site-1',
          name: 'Blue Hole',
          country: 'Belize',
          location: GeoPoint(17.3, -87.5),
          altitude: 450,
          waterType: WaterType.fresh,
        ),
        trip: Trip(
          id: 'trip-1',
          name: 'Belize 2024',
          startDate: taken,
          endDate: taken,
          createdAt: taken,
          updatedAt: taken,
        ),
        diveCenter: DiveCenter(
          id: 'c1',
          name: 'Reef Divers',
          createdAt: taken,
          updatedAt: taken,
        ),
        weights: const [
          DiveWeight(
            id: 'w1',
            diveId: 'd2',
            weightType: WeightType.belt,
            amountKg: 4,
            label: 'belt',
          ),
        ],
      );
      final doc = diveDocument(linked);
      expect(doc['site'], {
        'id': 'site-1',
        'name': 'Blue Hole',
        'country': 'Belize',
        'region': null,
        'latitude': 17.3,
        'longitude': -87.5,
        'altitude_m': 450.0,
        'water_type': 'fresh',
      });
      // The dive's own keys stay its own values (issue #5040): the site's
      // are read through, and an agent writing them back would pin them.
      expect(doc['altitude_m'], isNull);
      expect(doc['water_type'], isNull);
      expect(doc['trip'], {'id': 'trip-1', 'name': 'Belize 2024'});
      expect(doc['dive_center'], {'id': 'c1', 'name': 'Reef Divers'});
      final weight = diveWeightDocument(linked.weights.single);
      expect(weight['amount_kg'], 4.0);
      expect(weight['type'], 'belt');
    });

    test('every diver-entered group maps to a unit-named key', () {
      final doc = diveDocument(
        Dive(
          id: 'full',
          dateTime: taken,
          entryTime: taken,
          exitTime: taken,
          runtime: const Duration(minutes: 50),
          entryLocation: const GeoPoint(1, 2),
          exitLocation: const GeoPoint(3, 4),
          airTemp: 28,
          visibility: Visibility.good,
          visibilityMaxMeters: 20,
          surfaceInterval: const Duration(hours: 1),
          currentStrength: CurrentStrength.light,
          entryMethod: EntryMethod.boat,
          exitMethod: EntryMethod.shore,
          waterType: WaterType.salt,
          weightAmount: 6,
          weightType: WeightType.belt,
          weightingFeedback: WeightingFeedback.correct,
          weightingFeedbackKg: 1,
          setpointHigh: 1.3,
          setpointDeco: 1.4,
          scrType: ScrType.cmf,
          scrInjectionRate: 8,
          assumedVo2: 1.1,
          diluentGas: const GasMix(o2: 21, he: 35),
          loopO2Avg: 28,
          scrubber: const ScrubberInfo(
            type: 'Sofnolime',
            ratedMinutes: 180,
            remainingMinutes: 120,
          ),
          windDirection: CurrentDirection.north,
          cloudCover: CloudCover.clear,
          weatherFetchedAt: taken,
        ),
      );
      expect(doc['entry_time'], '2024-05-01T10:00:00.000Z');
      expect(doc['runtime_s'], 3000);
      expect(doc['exit_location'], {'latitude': 3.0, 'longitude': 4.0});
      expect(doc['air_temp_c'], 28.0);
      expect(doc['visibility'], 'good');
      expect(doc['visibility_max_m'], 20.0);
      expect(doc['surface_interval_s'], 3600);
      expect(doc['current_strength'], 'light');
      expect(doc['entry_method'], 'boat');
      expect(doc['water_type'], 'salt');
      expect(doc['weight_kg'], 6.0);
      expect(doc['weight_type'], 'belt');
      expect(doc['weighting_feedback'], 'correct');
      expect(doc['setpoint_high_bar'], 1.3);
      expect(doc['scr_type'], 'cmf');
      expect(doc['scr_injection_rate_l_min'], 8.0);
      expect(doc['assumed_vo2_l_min'], 1.1);
      expect(doc['diluent_o2_fraction'], closeTo(0.21, 1e-9));
      expect(doc['diluent_he_fraction'], closeTo(0.35, 1e-9));
      expect(doc['loop_o2_avg_percent'], 28.0);
      expect((doc['scrubber'] as Map)['rated_minutes'], 180);
      expect(doc['wind_direction'], 'north');
      expect(doc['cloud_cover'], 'clear');
      expect(doc['weather_fetched_at'], '2024-05-01T10:00:00.000Z');
    });

    test('a data source keeps its unit-named measures', () {
      final doc = diveDataSourceDocument(
        DiveDataSource(
          id: 's',
          diveId: 'd',
          isPrimary: true,
          maxDepth: 30,
          duration: 2700,
          waterTemp: 24,
          entryTime: taken,
          maxAscentRate: 9,
          cns: 12,
          importedAt: taken,
          createdAt: taken,
        ),
      );
      expect(doc['max_depth_m'], 30.0);
      expect(doc['duration_s'], 2700);
      expect(doc['water_temp_c'], 24.0);
      expect(doc['entry_time'], '2024-05-01T10:00:00.000Z');
      expect(doc['max_ascent_rate_m_min'], 9.0);
      expect(doc['cns_percent'], 12.0);
      expect(doc['imported_at'], '2024-05-01T10:00:00.000Z');
    });

    test('a scenario lists its interventions as JSON', () {
      final doc = diveScenarioDocument(
        DiveScenario(
          id: 'x',
          diveId: 'd',
          name: 'Lost tank',
          branchSeconds: 600,
          mode: ScenarioMode.replan,
          interventions: const [LoseTankIntervention(tankId: 't')],
          createdAt: taken,
          updatedAt: taken,
        ),
      );
      expect(doc['branch_s'], 600);
      expect(doc['mode'], 'replan');
      expect((doc['interventions'] as List).cast<Map>().single['tankId'], 't');
    });
  });
}
