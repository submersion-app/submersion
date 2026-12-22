import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_site_snap.dart';

import '../../../../helpers/test_database.dart';

/// The dive types a site adds when a dive is linked to it outside the dive
/// form (bulk site relink, imports, MCP writes): its own list, else its
/// types under the diver's mapping (issue #2026).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'D', 0, 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  Future<void> site(
    String id, {
    List<String> types = const [],
    String? own,
  }) async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      'INSERT INTO dive_sites (id, diver_id, name, dive_type_ids, '
      "created_at, updated_at) VALUES (?, 'd1', ?, ?, 0, 0)",
      [id, id, own],
    );
    for (final type in types) {
      await db.customStatement(
        'INSERT INTO site_site_types (id, site_id, site_type_id, created_at) '
        'VALUES (?, ?, ?, 0)',
        ['$id-$type', id, type],
      );
    }
  }

  Future<void> link(String siteType, String diveType, {bool linked = true}) =>
      DatabaseService.instance.database.customStatement(
        'INSERT INTO site_type_dive_types (id, diver_id, site_type_id, '
        'dive_type_id, linked, created_at, updated_at) '
        "VALUES (?, 'd1', ?, ?, ?, 0, 0)",
        ['$siteType-$diveType', siteType, diveType, linked ? 1 : 0],
      );

  test('a wreck site with no edits adds wreck, as before', () async {
    await site('s', types: ['wreck']);
    expect(await diveTypeIdsForSite('s', 'd1'), ['wreck']);
  });

  test('a linked pair adds its dive type', () async {
    await site('s', types: ['quarry']);
    await link('quarry', 'training');
    expect(await diveTypeIdsForSite('s', 'd1'), ['training']);
  });

  test('an unlinked name match adds nothing', () async {
    await site('s', types: ['wreck']);
    await link('wreck', 'wreck', linked: false);
    expect(await diveTypeIdsForSite('s', 'd1'), isEmpty);
  });

  test('a site own list replaces its types', () async {
    await site('s', types: ['cenote'], own: '["cave"]');
    await link('cenote', 'cavern');
    expect(await diveTypeIdsForSite('s', 'd1'), ['cave']);
  });

  test('a site own list needs no site types', () async {
    await site('s', own: '["night"]');
    expect(await diveTypeIdsForSite('s', 'd1'), ['night']);
  });

  test('an own empty list adds nothing', () async {
    await site('s', types: ['wreck'], own: '[]');
    expect(await diveTypeIdsForSite('s', 'd1'), isEmpty);
  });

  test('another diver mapping does not apply', () async {
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d2', 'E', 0, 0)",
    );
    await site('s', types: ['quarry']);
    await link('quarry', 'training');
    expect(await diveTypeIdsForSite('s', 'd2'), isEmpty);
  });
}
