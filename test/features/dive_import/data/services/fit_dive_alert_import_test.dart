import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/garmin_connect/garmin_dive_mapper.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_import/data/services/fit_parser_service.dart';
import 'package:submersion/features/dive_import/data/services/parsed_profile_event_mapper.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/fit_dive_alert.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/fit_import_parser.dart';

import '../../../../helpers/test_database.dart';

const _fixture = 'test/dives/005_oc-trimix-two-deco-gases.fit';

/// Issue #5447: the alerts a Garmin watch logged reach the dive, through the
/// Garmin Connect import and through a FIT file alike.
void main() {
  // What the watch logged on this dive, in no particular order.
  const logged = {
    FitDiveAlert.ndlReached: 1,
    FitDiveAlert.approachingNdl: 2,
    FitDiveAlert.ppO2Warning: 2,
    FitDiveAlert.decoCeilingBroken: 1,
    FitDiveAlert.decoComplete: 1,
    FitDiveAlert.ascentCritical: 3,
  };

  Map<FitDiveAlert, int> count(Iterable<FitDiveAlert?> alerts) {
    final counts = <FitDiveAlert, int>{};
    for (final alert in alerts) {
      counts.update(alert!, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  final bytes = File(_fixture).readAsBytesSync();

  test('the parsed dive carries the alerts on its own timeline', () async {
    final dive = (await const FitParserService().parseFitFile(bytes))!;

    expect(count(dive.alerts.map((a) => a.alert)), logged);
    for (final alert in dive.alerts) {
      expect(alert.timeSeconds, inInclusiveRange(0, dive.durationSeconds));
    }
  });

  test('a FIT file import turns each alert into an event', () async {
    final payload = await const FitImportParser().parse(bytes);
    final dive = payload.entitiesOf(ImportEntityType.dives).single;
    final events = profileEventsFromParsed(
      diveId: 'd1',
      eventMaps: (dive['events'] as List).cast<Map<String, dynamic>>(),
      now: DateTime.utc(2026),
      onSkipped: fail,
    );

    expect(count(events.map(FitDiveAlert.of)), logged);
    for (final event in events) {
      expect(event.severity, FitDiveAlert.of(event)!.severity);
      expect(event.depth, greaterThan(0));
    }
  });

  group('a Garmin Connect import', () {
    late AppDatabase db;

    setUp(() async => db = await setUpTestDatabase());
    tearDown(() async => tearDownTestDatabase());

    test('stores every alert type with its severity and code', () async {
      final start = DateTime.utc(2026, 3, 15, 10);
      final dive = GarminDiveMapper.map(
        ImportedDive(
          sourceId: 'garmin-1',
          source: ImportSource.garmin,
          startTime: start,
          endTime: start.add(const Duration(minutes: 30)),
          maxDepth: 18,
          profile: const [
            ImportedProfileSample(timeSeconds: 0, depth: 0),
            ImportedProfileSample(timeSeconds: 600, depth: 18),
          ],
          alerts: [
            for (final alert in FitDiveAlert.values)
              ImportedDiveAlert(timeSeconds: alert.code * 10, alert: alert),
          ],
        ),
        activityId: 1,
      ).dive;
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: const Value('computer-1'),
              name: const Value('Garmin Descent'),
              manufacturer: const Value('Garmin'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      final diveId = await DiveComputerRepository().importProfile(
        computerId: 'computer-1',
        profileStartTime: start,
        points: const DiveParser().parseProfile(dive),
        durationSeconds: 1800,
        events: [
          for (final e in dive.events)
            EventData(
              timestamp: e.timeSeconds,
              type: e.type,
              value: e.value,
              severity: e.severity,
            ),
        ],
      );

      final rows =
          await (db.select(db.diveProfileEvents)
                ..where((t) => t.diveId.equals(diveId))
                ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
              .get();
      expect(rows.map((r) => (r.timestamp, r.eventType, r.value)), [
        for (final alert in FitDiveAlert.values)
          (alert.code * 10, alert.eventType.name, alert.nativeCode.toDouble()),
      ]);
      expect(rows.map((r) => r.severity), [
        for (final alert in FitDiveAlert.values) alert.severity.name,
      ]);
      expect(
        {for (final r in rows) r.eventType: r.severity},
        {
          'decompressionDive': 'info',
          'lowNoDecoTime': 'warning',
          'ppO2High': 'alert',
          'ppO2Low': 'alert',
          'decoViolation': 'alert',
          'decoStopEnd': 'info',
          'missedStop': 'alert',
          'safetyStopEnd': 'info',
          'cnsWarning': 'warning',
          'cnsCritical': 'alert',
          'ascentRateCritical': 'alert',
          'safetyStopStart': 'info',
        },
      );
    });
  });
}
