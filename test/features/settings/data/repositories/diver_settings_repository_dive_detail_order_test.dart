import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_section_defaults.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

typedef _Id = DiveDetailSectionId;

/// The default that shipped from Sep 2026 to v1.8.8, the one v1.8.9 replaces.
final _oldDefault = kShippedDiveDetailOrders[3];

String _listJson(List<_Id> ids, {Set<_Id> hidden = const {}}) => jsonEncode([
  for (final id in ids) {'id': id.name, 'visible': !hidden.contains(id)},
]);

List<_Id> _ids(List<DiveDetailSectionConfig> sections) => [
  for (final s in sections) s.id,
];

void main() {
  test('the flag is off by default and copyWith carries it', () {
    const settings = AppSettings();
    expect(settings.diveDetailOrderCustomised, isFalse);
    expect(
      settings
          .copyWith(diveDetailOrderCustomised: true)
          .diveDetailOrderCustomised,
      isTrue,
    );
    expect(
      settings
          .copyWith(diveDetailOrderCustomised: true)
          .copyWith(clearDiveDetailSections: true)
          .diveDetailOrderCustomised,
      isFalse,
    );
  });

  group('DiverSettingsRepository dive detail order', () {
    late AppDatabase db;
    late DiverSettingsRepository repository;

    setUp(() async {
      db = await setUpTestDatabase();
      repository = DiverSettingsRepository();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd1',
              name: 'Test Diver',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await repository.createSettingsForDiver('d1');
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    /// Writes the row's saved list and flag directly, as a build from before
    /// the flag, or a synced copy, leaves them.
    Future<void> store(String json, {required bool customised}) =>
        (db.update(
          db.diverSettings,
        )..where((t) => t.diverId.equals('d1'))).write(
          DiverSettingsCompanion(
            diveDetailSections: Value(json),
            diveDetailOrderCustomised: Value(customised),
          ),
        );

    test('a new diver reads the new default with the flag off', () async {
      final loaded = await repository.getSettingsForDiver('d1');
      expect(_ids(loaded!.diveDetailSections), _Id.values);
      expect(loaded.diveDetailOrderCustomised, isFalse);
    });

    test('an old default row reads the new order', () async {
      await store(
        _listJson(_oldDefault, hidden: {_Id.media, _Id.incidents}),
        customised: false,
      );
      final loaded = await repository.getSettingsForDiver('d1');
      expect(_ids(loaded!.diveDetailSections), _Id.values);
      final media = loaded.diveDetailSections.firstWhere(
        (s) => s.id == _Id.media,
      );
      expect(media.visible, isFalse);
      expect(loaded.diveDetailOrderCustomised, isFalse);
    });

    test('custom order with flag false reads customised', () async {
      final custom = List.of(_oldDefault)
        ..remove(_Id.notes)
        ..insert(0, _Id.notes);
      await store(_listJson(custom), customised: false);
      final loaded = await repository.getSettingsForDiver('d1');
      expect(_ids(loaded!.diveDetailSections), custom);
      expect(loaded.diveDetailOrderCustomised, isTrue);
    });

    test('flag set keeps an old default', () async {
      await store(_listJson(_oldDefault), customised: true);
      final loaded = await repository.getSettingsForDiver('d1');
      expect(_ids(loaded!.diveDetailSections), _oldDefault);
      expect(loaded.diveDetailOrderCustomised, isTrue);
    });

    test('the flag round-trips through update', () async {
      await repository.updateSettingsForDiver(
        'd1',
        const AppSettings(diveDetailOrderCustomised: true),
      );
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.diveDetailOrderCustomised, isTrue);
    });

    /// The row's stored list and flag, as a peer on an older build reads
    /// them.
    Future<(String?, bool)> raw() async {
      final row = await (db.select(
        db.diverSettings,
      )..where((t) => t.diverId.equals('d1'))).getSingle();
      return (row.diveDetailSections, row.diveDetailOrderCustomised);
    }

    /// Saves an unrelated change the way the notifier does: against the
    /// settings it loaded.
    Future<void> saveUnrelatedChange(AppSettings loaded) =>
        repository.updateSettingsForDiver(
          'd1',
          loaded.copyWith(showDiveFigure: !loaded.showDiveFigure),
          previous: loaded,
        );

    test('an unrelated save writes the resolved order to the row', () async {
      await store(
        _listJson(_oldDefault, hidden: {_Id.media, _Id.incidents}),
        customised: false,
      );
      final loaded = await repository.getSettingsForDiver('d1');
      await saveUnrelatedChange(loaded!);

      final (json, customised) = await raw();
      expect(
        json,
        DiveDetailSectionConfig.sectionsToJson(loaded.diveDetailSections),
      );
      expect(_ids(DiveDetailSectionConfig.sectionsFromJson(json)), _Id.values);
      expect(customised, isFalse);
    });

    test('an unrelated save records a custom order as customised', () async {
      final custom = List.of(_oldDefault)
        ..remove(_Id.notes)
        ..insert(0, _Id.notes);
      await store(_listJson(custom), customised: false);
      final loaded = await repository.getSettingsForDiver('d1');
      await saveUnrelatedChange(loaded!);

      final (json, customised) = await raw();
      expect(_ids(DiveDetailSectionConfig.sectionsFromJson(json)), custom);
      expect(customised, isTrue);
    });

    // A fact group's save stamps only its own clock (issues #3748, #5844);
    // bringing the order along would stamp the row clock and republish
    // every other setting over a peer's newer change.
    test('a fact group save leaves the stored order alone', () async {
      final oldJson = _listJson(_oldDefault);
      await store(oldJson, customised: false);
      final loaded = await repository.getSettingsForDiver('d1');
      await repository.updateSettingsForDiver(
        'd1',
        loaded!.copyWith(marineLifeNamingLevel: 'surer'),
        previous: loaded,
      );

      final (json, customised) = await raw();
      expect(json, oldJson);
      expect(customised, isFalse);
    });

    test('a save never overwrites a list a peer changed since', () async {
      await store(_listJson(_oldDefault), customised: false);
      final loaded = await repository.getSettingsForDiver('d1');
      final peers = List.of(_oldDefault)
        ..remove(_Id.tags)
        ..insert(0, _Id.tags);
      await store(_listJson(peers), customised: true);

      await saveUnrelatedChange(loaded!);

      final (json, customised) = await raw();
      expect(json, _listJson(peers));
      expect(customised, isTrue);
    });
  });
}
