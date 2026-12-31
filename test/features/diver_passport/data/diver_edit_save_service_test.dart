import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' hide Diver;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/presentation/change_log_labels.dart';
import 'package:submersion/features/diver_passport/data/services/diver_edit_save_service.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_edit_fields.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../helpers/test_database.dart';

/// The passport's sitting is written as one History entry, and writes only
/// what it changed.
void main() {
  late AppDatabase db;
  late DiverRepository divers;
  late DiverEditSaveService service;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    divers = DiverRepository();
    service = DiverEditSaveService(divers);
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('d'),
            name: Value('Sam'),
            email: Value('sam@example.com'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<Diver> stored() async => (await divers.getDiverById('d'))!;

  Future<Object?> save(EditSession<Diver> session) => service.save(
    diverId: 'd',
    apply: session.applyTo,
    changedCardIds: session.changedCardIds,
  );

  Future<List<String?>> labels() async {
    await ChangeLogRepository().settleAll();
    final rows = await db
        .customSelect('SELECT label FROM change_log_operations')
        .get();
    return [for (final row in rows) row.read<String?>('label')];
  }

  test('a sitting is one History entry naming the card', () async {
    final before = (await labels()).length;
    final session = EditSession<Diver>(await stored())
      ..set(diverNameField, ' Sam Reef ')
      ..set(diverEmailField, '');
    expect(await save(session), isNotNull);

    final after = await stored();
    expect(after.name, 'Sam Reef');
    expect(after.email, isNull);
    final all = await labels();
    expect(all, hasLength(before + 1));
    expect(
      changeLogStoredLabel(AppLocalizationsEn(), all.last!),
      contains('Personal Info'),
    );
  });

  test('a value changed underneath meanwhile is kept', () async {
    final session = EditSession<Diver>(await stored())
      ..set(diverPhoneField, '123');
    await divers.updateDiver((await stored()).copyWith(email: 'new@b.nl'));
    await save(session);
    expect((await stored()).email, 'new@b.nl');
    expect((await stored()).phone, '123');
  });

  test('hours and minutes each keep the other part', () async {
    final session = EditSession<Diver>(
      (await stored()).copyWith(priorDiveTimeSeconds: 2 * 3600 + 15 * 60),
    )..set(diverPriorHoursField, 3);
    expect(session.working.priorDiveTimeSeconds, 3 * 3600 + 15 * 60);
    session.set(diverPriorMinutesField, null);
    expect(session.working.priorDiveTimeSeconds, 3 * 3600);
    session.set(diverPriorHoursField, null);
    expect(session.working.priorDiveTimeSeconds, isNull);
  });

  test('nothing changed writes nothing', () async {
    final session = EditSession<Diver>(await stored())
      ..set(diverNameField, 'Sam ');
    expect(await save(session), isNull);
  });
}
