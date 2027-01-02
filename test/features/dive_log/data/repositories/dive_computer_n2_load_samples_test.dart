import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5447: a downloaded Garmin dive keeps the watch's N2 loading from the
/// downloaded sample through to the stored profile.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  test('an imported profile stores the N2 load', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('computer-1'),
            name: const Value('Garmin Descent'),
            manufacturer: const Value('Garmin'),
            model: const Value('Descent'),
            serialNumber: const Value('SN-5447'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final points = const DiveParser().parseProfile(
      DownloadedDive(
        startTime: DateTime.utc(2026, 3, 15, 10),
        durationSeconds: 120,
        maxDepth: 6.0,
        profile: const [
          ProfileSample(timeSeconds: 0, depth: 0.0, n2Load: 0),
          ProfileSample(timeSeconds: 60, depth: 5.0, n2Load: 12),
          ProfileSample(timeSeconds: 120, depth: 6.0),
        ],
      ),
    );

    final diveId = await DiveComputerRepository().importProfile(
      computerId: 'computer-1',
      profileStartTime: DateTime(2026, 3, 15, 10),
      points: points,
      durationSeconds: 120,
    );

    final stored = await DiveRepository().getMergedProfile(diveId);
    expect(stored.map((p) => p.n2Load), [0, 12, null]);
  });
}
