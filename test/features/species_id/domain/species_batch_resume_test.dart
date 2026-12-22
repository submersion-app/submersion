import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';

/// What a run over many dives keeps to carry on after an app restart
/// (issue #5127).
void main() {
  const resume = SpeciesBatchResume(
    dives: [
      PlannedDive(diveId: 'd1', items: 3, toLookAt: 2),
      PlannedDive(diveId: 'd2', items: 1, toLookAt: 1),
    ],
    onDeviceOnly: true,
    fresh: false,
    database: '/logbook.db',
  );

  test('reads back what it wrote', () {
    expect(SpeciesBatchResume.tryParse(resume.encode()), resume);
  });

  test('reads back the videos and pass of each step (issue #5406)', () {
    const steps = SpeciesBatchResume(
      dives: [
        PlannedDive(
          diveId: 'd1',
          items: 2,
          toLookAt: 2,
          videos: 1,
          only: MediaType.photo,
        ),
        PlannedDive(
          diveId: 'd1',
          items: 1,
          toLookAt: 1,
          videos: 1,
          only: MediaType.video,
        ),
      ],
      onDeviceOnly: false,
      fresh: false,
      database: '/logbook.db',
    );
    expect(SpeciesBatchResume.tryParse(steps.encode()), steps);
  });

  test('a step kept before the passes reads as both kinds', () {
    final raw = jsonEncode({
      'v': 1,
      'database': '/logbook.db',
      'dives': [
        {'id': 'd1', 'items': 2, 'toLookAt': 2},
      ],
    });
    final d = SpeciesBatchResume.tryParse(raw)!.dives.single;
    expect(d.only, isNull);
    expect(d.videos, 0);
  });

  test('its plan runs the same dives with the same counts', () {
    expect(resume.plan.dives, resume.dives);
    expect(resume.plan.items, 4);
  });

  test('anything not written by it reads as nothing to resume', () {
    for (final raw in [
      null,
      '',
      'not json',
      '[]',
      '{}',
      jsonEncode({'v': 1, 'dives': 'd1', 'database': '/a'}),
      jsonEncode({
        'v': 1,
        'database': '/a',
        'dives': [
          {'id': 'd1', 'items': 'three', 'toLookAt': 1},
        ],
      }),
      jsonEncode({
        'v': 99,
        'database': '/a',
        'dives': [
          {'id': 'd1', 'items': 1, 'toLookAt': 1},
        ],
      }),
    ]) {
      expect(SpeciesBatchResume.tryParse(raw), isNull, reason: '$raw');
    }
  });

  test('no dives left is nothing to resume', () {
    const empty = SpeciesBatchResume(
      dives: [],
      onDeviceOnly: false,
      fresh: false,
      database: '/a',
    );
    expect(SpeciesBatchResume.tryParse(empty.encode()), isNull);
  });

  test('missing flags read as off', () {
    final parsed = SpeciesBatchResume.tryParse(
      jsonEncode({
        'v': 1,
        'database': '/a',
        'dives': [
          {'id': 'd1', 'items': 1, 'toLookAt': 1},
        ],
      }),
    );
    expect(parsed!.onDeviceOnly, isFalse);
    expect(parsed.fresh, isFalse);
  });
}
