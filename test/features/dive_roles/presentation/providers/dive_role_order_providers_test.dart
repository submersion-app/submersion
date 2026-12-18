import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// allDiveRolesProvider in the diver's own order (issue #5581).
void main() {
  late MockSettingsNotifier settings;

  Future<void> insertCustom(String id, String name, int sortOrder) =>
      DatabaseService.instance.database.customStatement(
        'INSERT INTO dive_roles (id, diver_id, name, is_built_in, sort_order, '
        "created_at, updated_at) VALUES ('$id', 'diver-1', '$name', 0, "
        '$sortOrder, 1000, 1000)',
      );

  setUp(() async {
    await setUpTestDatabase();
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    await insertCustom('captain', 'Boat Captain', 100);
    await insertCustom('photo', 'Photographer', 101);
    settings = MockSettingsNotifier();
  });

  tearDown(tearDownTestDatabase);

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
        settingsProvider.overrideWith((ref) => settings),
      ].cast(),
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<List<String>> ids(ProviderContainer c) async => [
    for (final r in await c.read(allDiveRolesProvider.future)) r.id,
  ];

  const defaultOrder = [...DiveRole.builtInIds, 'captain', 'photo'];

  test('with no stored order the built-ins lead in seed order, then the '
      'custom roles', () async {
    expect(await ids(makeContainer()), defaultOrder);
  });

  test('a stored order leads, the rest follow in the default order', () async {
    await settings.setDiveRoleOrder(const ['captain', 'diveGuide', 'student']);
    final listed = await ids(makeContainer());
    expect(listed.take(3), ['captain', 'diveGuide', 'student']);
    expect(listed.skip(3).toList(), [
      for (final id in defaultOrder)
        if (!{'captain', 'diveGuide', 'student'}.contains(id)) id,
    ]);
  });

  test('a custom role created after reordering lands at the end', () async {
    final c = makeContainer();
    await settings.setDiveRoleOrder([...(await ids(c)).reversed]);
    await insertCustom('aardvark', 'Aardvark', 102);
    c.invalidate(allDiveRolesProvider);
    expect((await ids(c)).last, 'aardvark');
  });

  test('reset returns to the default order', () async {
    await settings.setDiveRoleOrder(const ['photo']);
    await settings.resetDiveRoleOrder();
    expect(await ids(makeContainer()), defaultOrder);
  });

  test('ranks follow the provider order', () async {
    await settings.setDiveRoleOrder(const ['student', 'captain']);
    final c = makeContainer();
    final listed = await ids(c);
    await c.read(diveRoleMapProvider.future);
    final ranks = c.read(diveRoleRanksProvider);
    expect(ranks['student'], 0);
    expect(ranks['captain'], 1);
    expect(ranks.length, listed.length);
  });

  test('the order provider follows the setting', () {
    final c = makeContainer();
    expect(c.read(diveRoleOrderProvider), isNull);
    settings.setDiveRoleOrder(const ['solo']);
    expect(c.read(diveRoleOrderProvider), ['solo']);
  });
}
