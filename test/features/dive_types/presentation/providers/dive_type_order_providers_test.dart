import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// diveTypesProvider in the diver's own order (issue #5418).
void main() {
  late MockSettingsNotifier settings;

  Future<void> insertCustom(String id, String name) =>
      DatabaseService.instance.database.customStatement(
        'INSERT INTO dive_types (id, diver_id, name, is_built_in, sort_order, '
        "created_at, updated_at) VALUES ('$id', 'diver-1', '$name', 0, 99, "
        '1000, 1000)',
      );

  setUp(() async {
    await setUpTestDatabase();
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    await insertCustom('kelp', 'Kelp forest');
    await insertCustom('muck', 'Muck');
    settings = MockSettingsNotifier();
  });

  tearDown(tearDownTestDatabase);

  ProviderContainer makeContainer({String locale = 'en'}) {
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        settingsProvider.overrideWith((ref) => settings),
        localeProvider.overrideWithValue(locale),
      ].cast(),
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<List<String>> ids(ProviderContainer c) async => [
    for (final t in await c.read(diveTypesProvider.future)) t.id,
  ];

  List<String> alphabetical(List<DiveTypeEntity> types, String locale) {
    final l10n = l10nForLocaleTag(locale);
    final sorted = [...types]
      ..sort(
        foldedTextComparator(
          (t) => t.localizedName(l10n),
          tieBreak: (t) => t.id,
        ),
      );
    return [for (final t in sorted) t.id];
  }

  test('with no stored order the types are alphabetical, built-in and '
      'custom mixed', () async {
    final c = makeContainer();
    final types = await c.read(diveTypesProvider.future);
    final listed = [for (final t in types) t.id];
    expect(listed, alphabetical(types, 'en'));
    // Kelp forest sits between the built-ins, not after them.
    expect(listed.indexOf('kelp'), lessThan(listed.indexOf('wreck')));
    expect(listed.indexOf('kelp'), greaterThan(listed.indexOf('altitude')));
  });

  test('a stored order leads, the rest follow alphabetically', () async {
    await settings.setDiveTypeOrder(const ['muck', 'wreck']);
    final c = makeContainer();
    final types = await c.read(diveTypesProvider.future);
    final listed = [for (final t in types) t.id];
    expect(listed.take(2), ['muck', 'wreck']);
    expect(listed.skip(2).toList(), alphabetical(types.skip(2).toList(), 'en'));
  });

  test('a custom type created after reordering lands at the end', () async {
    final c = makeContainer();
    await settings.setDiveTypeOrder(await ids(c));
    await insertCustom('aardvark', 'Aardvark');
    c.invalidate(diveTypesProvider);
    expect((await ids(c)).last, 'aardvark');
  });

  test('a German diver sees German names in order', () async {
    final c = makeContainer(locale: 'de');
    final types = await c.read(diveTypesProvider.future);
    expect([for (final t in types) t.id], alphabetical(types, 'de'));
  });

  test('reset returns to alphabetical', () async {
    await settings.setDiveTypeOrder(const ['wreck']);
    await settings.resetDiveTypeOrder();
    final c = makeContainer();
    final types = await c.read(diveTypesProvider.future);
    expect([for (final t in types) t.id], alphabetical(types, 'en'));
  });

  test('ranks follow the provider order', () async {
    await settings.setDiveTypeOrder(const ['night', 'kelp']);
    final c = makeContainer();
    final listed = await ids(c);
    final ranks = c.read(diveTypeRanksProvider);
    expect(ranks['night'], 0);
    expect(ranks['kelp'], 1);
    expect(ranks.length, listed.length);
  });

  test('the order provider follows the setting', () {
    final c = makeContainer();
    expect(c.read(diveTypeOrderProvider), isNull);
    settings.setDiveTypeOrder(const ['boat']);
    expect(c.read(diveTypeOrderProvider), ['boat']);
  });
}
