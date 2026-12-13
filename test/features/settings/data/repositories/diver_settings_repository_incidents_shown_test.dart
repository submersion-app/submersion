import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The default list with Near-misses switched to [shown].
List<DiveDetailSectionConfig> _sections({required bool shown}) => [
  for (final s in DiveDetailSectionConfig.defaultSections)
    s.id == DiveDetailSectionId.incidents ? s.copyWith(visible: shown) : s,
];

bool _incidentsShown(AppSettings settings) => settings.diveDetailSections.shows(
  DiveDetailSectionId.incidents,
  gauge: false,
);

/// Reads every key as unset, as [AppSettingsRepository.getRawSetting] does
/// when its read fails: it logs the error and returns null.
class _UnreadableSettings extends AppSettingsRepository {
  @override
  Future<String?> getRawSetting(String key) async => null;
}

void main() {
  late AppDatabase db;
  late DiverSettingsRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiverSettingsRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['d1', 'd2']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: 'Diver $id',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await repository.createSettingsForDiver(id);
    }
  });

  tearDown(tearDownTestDatabase);

  /// Saves the list the way a build from before Near-misses does: every
  /// entry it knows, the incidents one dropped.
  Future<void> saveAsOlderBuild(String diverId) async {
    await (db.update(
      db.diverSettings,
    )..where((t) => t.diverId.equals(diverId))).write(
      DiverSettingsCompanion(
        diveDetailSections: Value(
          jsonEncode([
            for (final id in DiveDetailSectionId.values)
              if (id != DiveDetailSectionId.incidents)
                {'id': id.name, 'visible': true},
          ]),
        ),
      ),
    );
  }

  Future<void> setShown(String diverId, {required bool shown}) async {
    final previous = (await repository.getSettingsForDiver(diverId))!;
    await repository.updateSettingsForDiver(
      diverId,
      previous.copyWith(diveDetailSections: _sections(shown: shown)),
      previous: previous,
    );
  }

  test('an older build saving the list leaves Near-misses on', () async {
    await setShown('d1', shown: true);

    await saveAsOlderBuild('d1');

    expect(
      _incidentsShown((await repository.getSettingsForDiver('d1'))!),
      isTrue,
    );
  });

  test('a diver who never turned it on keeps it off', () async {
    await setShown('d1', shown: true);

    await saveAsOlderBuild('d2');

    expect(
      _incidentsShown((await repository.getSettingsForDiver('d2'))!),
      isFalse,
    );
  });

  test('turning it off is kept too', () async {
    await setShown('d1', shown: true);
    await setShown('d1', shown: false);

    await saveAsOlderBuild('d1');

    expect(
      _incidentsShown((await repository.getSettingsForDiver('d1'))!),
      isFalse,
    );
    expect(await DiveIncidentsShownStore().read(), isEmpty);
  });

  test('a save that leaves the section alone writes no key', () async {
    final previous = (await repository.getSettingsForDiver('d1'))!;
    await repository.updateSettingsForDiver(
      'd1',
      previous.copyWith(diveDetailLayout: previous.diveDetailLayout),
      previous: previous,
    );

    final row =
        await (db.select(db.settings)
              ..where((t) => t.key.equals(DiveIncidentsShownStore.settingKey)))
            .getSingleOrNull();
    expect(row, isNull);
  });

  test('two divers recorded at once both stay in the key', () async {
    final shown = _sections(shown: true);
    final store = DiveIncidentsShownStore();

    await Future.wait([store.record('d1', shown), store.record('d2', shown)]);

    expect(await store.read(), {'d1', 'd2'});
  });

  test('a failed read of the key never saves over it', () async {
    await setShown('d1', shown: true);

    await DiveIncidentsShownStore(
      _UnreadableSettings(),
    ).record('d2', _sections(shown: true));

    expect(await DiveIncidentsShownStore().read(), {'d1', 'd2'});
  });

  test("deleting a diver's settings takes them out of the key", () async {
    await setShown('d1', shown: true);
    await setShown('d2', shown: true);

    await repository.deleteSettingsForDiver('d1');

    expect(await DiveIncidentsShownStore().read(), {'d2'});
  });

  /// Overwrites the key the way a sync does when another device's copy of
  /// it wins.
  Future<void> syncKey(Set<String> divers) => db
      .into(db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(
          key: DiveIncidentsShownStore.settingKey,
          value: Value(jsonEncode(divers.toList())),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

  test('a diver a synced copy of the key lost comes back', () async {
    await setShown('d1', shown: true);
    await setShown('d2', shown: true);
    // Another device turned on only d2 before syncing, and its copy won.
    await syncKey({'d2'});

    await repository.reconcileIncidentsShown();
    await saveAsOlderBuild('d1');

    expect(await DiveIncidentsShownStore().read(), {'d1', 'd2'});
    expect(
      _incidentsShown((await repository.getSettingsForDiver('d1'))!),
      isTrue,
    );
  });

  test('the reconcile drops a diver whose list has it off', () async {
    await setShown('d1', shown: false);
    await syncKey({'d1'});

    await repository.reconcileIncidentsShown();

    expect(await DiveIncidentsShownStore().read(), isEmpty);
  });

  test('the reconcile leaves a list without the entry alone', () async {
    await setShown('d1', shown: true);
    await saveAsOlderBuild('d1');
    await syncKey({});

    await repository.reconcileIncidentsShown();

    expect(await DiveIncidentsShownStore().read(), isEmpty);
  });

  // A desktop pop-out window reads settings and must never write them.
  test('reading settings never rewrites the key', () async {
    await setShown('d1', shown: true);
    await syncKey({});

    await repository.getSettingsForDiver('d1');

    expect(await DiveIncidentsShownStore().read(), isEmpty);
  });

  test('a change to the key reloads the diver settings watchers', () async {
    var ticks = 0;
    final subscription = repository.watchSettingsChanges().listen(
      (_) => ticks++,
    );
    addTearDown(subscription.cancel);

    await DiveIncidentsShownStore().record('d1', _sections(shown: true));
    await pumpEventQueue();

    expect(ticks, greaterThan(0));
  });
}
