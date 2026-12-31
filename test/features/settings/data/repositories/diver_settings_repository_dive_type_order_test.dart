import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// diver_settings.dive_type_order (issue #5418): the codec and the round
/// trip through the repository.
void main() {
  group('codec', () {
    test('no order encodes as null', () {
      expect(encodeDiveTypeOrder(null), isNull);
      expect(encodeDiveTypeOrder(const []), isNull);
    });

    test('an order encodes as a JSON list in order', () {
      expect(encodeDiveTypeOrder(const ['wreck', 'boat']), '["wreck","boat"]');
    });

    test('null, empty and malformed values decode as no order', () {
      for (final raw in [null, '', 'not json', '{}', '[]']) {
        expect(decodeDiveTypeOrder(raw), isNull, reason: '$raw');
      }
    });

    test('non-string entries and repeats are dropped', () {
      expect(decodeDiveTypeOrder('["wreck",3,"boat","wreck"]'), [
        'wreck',
        'boat',
      ]);
    });

    test('a round trip keeps the order', () {
      const order = ['night', 'kelp', 'wreck'];
      expect(decodeDiveTypeOrder(encodeDiveTypeOrder(order)), order);
    });
  });

  group('repository', () {
    late DiverSettingsRepository repository;

    Future<void> insertDiver(String id) =>
        DatabaseService.instance.database.customStatement(
          'INSERT INTO divers (id, name, created_at, updated_at) '
          "VALUES ('$id', '$id', 1000, 1000)",
        );

    setUp(() async {
      await setUpTestDatabase();
      await insertDiver('d1');
      await insertDiver('d2');
      repository = DiverSettingsRepository();
    });

    tearDown(tearDownTestDatabase);

    test('a new diver has no order', () async {
      await repository.createSettingsForDiver('d1');
      expect(
        (await repository.getSettingsForDiver('d1'))!.diveTypeOrder,
        isNull,
      );
    });

    test('create, update and clear round trip the order', () async {
      await repository.createSettingsForDiver(
        'd1',
        settings: const AppSettings(diveTypeOrder: ['wreck', 'boat']),
      );
      var settings = await repository.getSettingsForDiver('d1');
      expect(settings!.diveTypeOrder, ['wreck', 'boat']);

      final updated = settings.copyWith(diveTypeOrder: ['boat', 'wreck']);
      await repository.updateSettingsForDiver(
        'd1',
        updated,
        previous: settings,
      );
      settings = await repository.getSettingsForDiver('d1');
      expect(settings!.diveTypeOrder, ['boat', 'wreck']);

      final cleared = settings.copyWith(clearDiveTypeOrder: true);
      await repository.updateSettingsForDiver(
        'd1',
        cleared,
        previous: settings,
      );
      expect(
        (await repository.getSettingsForDiver('d1'))!.diveTypeOrder,
        isNull,
      );
    });

    test('the order is per diver', () async {
      await repository.createSettingsForDiver(
        'd1',
        settings: const AppSettings(diveTypeOrder: ['night']),
      );
      await repository.createSettingsForDiver('d2');
      expect(
        (await repository.getSettingsForDiver('d2'))!.diveTypeOrder,
        isNull,
      );
      expect((await repository.getSettingsForDiver('d1'))!.diveTypeOrder, [
        'night',
      ]);
    });
  });
}
