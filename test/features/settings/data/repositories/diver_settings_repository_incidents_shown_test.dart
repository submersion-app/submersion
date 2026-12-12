import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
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

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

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
}
