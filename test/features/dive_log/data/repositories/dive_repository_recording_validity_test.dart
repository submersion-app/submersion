import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    expect(db.dives.recordingValidity.name, 'recording_validity');
  });

  tearDown(tearDownTestDatabase);

  test(
    'persists an uncertain exposure and reads it through both paths',
    () async {
      final created = await repository.createDive(
        Dive(
          id: 'uncertain',
          dateTime: DateTime.utc(2026, 1, 1),
          recordingValidity: DiveRecordingValidity.uncertainExposure,
        ),
      );
      await repository.updateDive(
        created.copyWith(recordingValidity: DiveRecordingValidity.nonExposure),
      );

      expect(
        (await repository.getDiveById('uncertain'))!.recordingValidity,
        DiveRecordingValidity.nonExposure,
      );
      expect(
        (await repository.getDivesByIdsWithoutSamples([
          'uncertain',
        ])).single.recordingValidity,
        DiveRecordingValidity.nonExposure,
      );
    },
  );

  test(
    'unknown stored validity is conservative and readable as valid',
    () async {
      await db
          .into(db.dives)
          .insert(
            const DivesCompanion(
              id: Value('legacy'),
              diveDateTime: Value(0),
              createdAt: Value(0),
              updatedAt: Value(0),
            ),
          );
      await db.customStatement(
        "UPDATE dives SET recording_validity = 'from-a-newer-peer' "
        "WHERE id = 'legacy'",
      );

      expect(
        (await repository.getDiveById('legacy'))!.recordingValidity,
        DiveRecordingValidity.valid,
      );
      expect(
        (await repository.getDivesByIdsWithoutSamples([
          'legacy',
        ])).single.recordingValidity,
        DiveRecordingValidity.valid,
      );
    },
  );
}
