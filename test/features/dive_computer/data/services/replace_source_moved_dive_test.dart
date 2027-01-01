import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Replace Source re-imports onto the dive the duplicate check found, by its
/// id. A time match missed a dive the diver had moved ("Fix dive times", a
/// hand-set start), after the dive had already been cleared, and gave the
/// fresh reading to a new dive with no diver.
void main() {
  late AppDatabase db;
  final computer = domain.DiveComputer.create(id: 'perdix', name: 'Perdix');

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('me', 'Me', 1, 1)",
    );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'perdix',
            name: 'Perdix',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  });
  tearDown(() => tearDownTestDatabase());

  DownloadedDive dive({double? otu}) => DownloadedDive(
    fingerprint: 'fp1',
    rawFingerprint: Uint8List.fromList(const [1, 2, 3, 4]),
    startTime: DateTime(2026, 10, 1, 9),
    durationSeconds: 1800,
    maxDepth: 18.0,
    otu: otu,
    profile: const [
      ProfileSample(timeSeconds: 0, depth: 0),
      ProfileSample(timeSeconds: 600, depth: 18),
      ProfileSample(timeSeconds: 1200, depth: 5),
    ],
    tanks: const [DownloadedTank(index: 0, o2Percent: 21)],
  );

  Future<void> download(DownloadedDive d, ImportMode mode) => DiveImportService(
    repository: DiveComputerRepository(),
    diveRepository: DiveRepository(),
  ).importDives(dives: [d], computer: computer, diverId: 'me', mode: mode);

  test('a dive moved by whole hours keeps its replaced reading', () async {
    await download(dive(), ImportMode.newOnly);
    final diveId = (await db.select(db.dives).getSingle()).id;
    // "Fix dive times" moved it two hours; the source keeps its fingerprint.
    const twoHours = 2 * 3600 * 1000;
    await db.customStatement(
      'UPDATE dives SET dive_date_time = dive_date_time + ?, '
      'entry_time = entry_time + ? WHERE id = ?',
      [twoHours, twoHours, diveId],
    );

    await download(dive(), ImportMode.replaceSource);

    final dives = await db.select(db.dives).get();
    expect(dives.map((d) => d.id), [diveId]);
    final sources = await db.select(db.diveDataSources).get();
    expect(sources.single.diveId, diveId);
    final series = await db.select(db.diveProfileSeries).get();
    expect(series.map((s) => s.diveId), [diveId]);
  });

  test('the dive keeps its own O2 exposure, as one matched by time does '
      '(#2555)', () async {
    await download(dive(otu: 12), ImportMode.newOnly);
    final diveId = (await db.select(db.dives).getSingle()).id;
    await db.customStatement('UPDATE dives SET otu = 30 WHERE id = ?', [
      diveId,
    ]);

    await download(dive(otu: 15), ImportMode.replaceSource);

    final row = await db.select(db.dives).getSingle();
    expect(row.otu, 30);
  });
}
