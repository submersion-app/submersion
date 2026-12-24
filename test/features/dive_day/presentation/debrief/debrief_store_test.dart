import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_answers.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A dive list whose refresh fails, as a read on a busy database can.
class _UnrefreshableList extends PaginatedDiveListNotifier {
  _UnrefreshableList(super.repository, super.ref);

  @override
  Future<void> refreshAfterWrite({
    required Dive? before,
    required Dive after,
    bool reloadRows = false,
  }) => Future.error(StateError('refresh failed'));
}

/// The debrief's store over the real save path and a real database (#6052).
void main() {
  late AppDatabase db;
  late DebriefStore store;
  final changeLog = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await insertDiver(db, 'me');
    await insertDive(db, 'd', diverId: 'me', notes: 'Plan: wall dive');
    await changeLog.settleAll();
    final container = ProviderContainer(
      overrides: (await getBaseOverrides()).cast(),
    );
    addTearDown(container.dispose);
    store = container.read(debriefStoreProvider);
  });
  tearDown(tearDownTestDatabase);

  test('an answer is written to the stored dive', () async {
    final changed = await store.save(
      'd',
      (dive) => withRating(dive, 4),
      debriefCardId(DebriefQuestion.rating),
    );

    expect(changed, isTrue);
    final row = await db
        .customSelect("SELECT rating, notes FROM dives WHERE id = 'd'")
        .getSingle();
    expect(row.data['rating'], 4);
    expect(row.data['notes'], 'Plan: wall dive');
    expect((await store.read('d'))!.rating, 4);
  });

  test('each answer builds on the one before it', () async {
    await store.save(
      'd',
      (dive) => withRating(dive, 4),
      debriefCardId(DebriefQuestion.rating),
    );
    await store.save(
      'd',
      (dive) => withNoteAdded(dive, 'Saw a turtle'),
      debriefCardId(DebriefQuestion.note),
    );

    final dive = (await store.read('d'))!;
    expect(dive.rating, 4);
    expect(dive.notes, 'Plan: wall dive\n\nSaw a turtle');
  });

  test('a list refresh that fails after the write is still a save', () async {
    final container = ProviderContainer(
      overrides: [
        ...await getBaseOverrides(),
        paginatedDiveListProvider.overrideWith(
          (ref) => _UnrefreshableList(ref.watch(diveRepositoryProvider), ref),
        ),
      ].cast(),
    );
    addTearDown(container.dispose);

    final changed = await container
        .read(debriefStoreProvider)
        .save(
          'd',
          (dive) => withRating(dive, 4),
          debriefCardId(DebriefQuestion.rating),
        );

    expect(changed, isTrue);
    expect((await store.read('d'))!.rating, 4);
  });

  test('an answer that changes nothing writes nothing', () async {
    final changed = await store.save(
      'd',
      (dive) => dive,
      debriefCardId(DebriefQuestion.rating),
    );

    expect(changed, isFalse);
  });

  test('a dive that is gone reads as null and refuses the save', () async {
    expect(await store.read('gone'), isNull);
    await expectLater(
      store.save(
        'gone',
        (dive) => withRating(dive, 4),
        debriefCardId(DebriefQuestion.rating),
      ),
      throwsStateError,
    );
  });
}
