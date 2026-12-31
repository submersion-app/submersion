import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';
import '../../../tool/demo_data/src/seeders/diver_seeder.dart';
import '../../../tool/demo_data/src/seeders/places_seeder.dart';
import '../../../tool/demo_data/src/seeders/seed_context.dart';
import 'seed_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DemoSeedContext ctx;

  setUpAll(() async {
    ctx = await seedContext();
    await DiverSeeder().seed(ctx);
    await PlacesSeeder().seed(ctx);
  });

  tearDownAll(tearDownTestDatabase);

  test('the demo diver is the default and has a settings row', () async {
    final row = await ctx.db
        .customSelect(
          "SELECT is_default FROM divers WHERE id = '${DemoSeedContext.diverId}'",
        )
        .getSingle();
    expect(row.read<bool>('is_default'), isTrue);
    expect(await countRows(ctx, 'diver_settings'), 2);
    expect(await countRows(ctx, 'diver_weight_entries'), 6);
    expect(await countRows(ctx, 'documents'), greaterThanOrEqualTo(2));
  });

  test('every story person is a buddy, and a custom role exists', () async {
    expect(await countRows(ctx, 'buddies'), ctx.plan.people.length);
    final roles = await ctx.db
        .customSelect("SELECT name FROM dive_roles WHERE name = 'Videographer'")
        .get();
    expect(roles, hasLength(1));
  });

  test('every site has coordinates from the catalogue and a type', () async {
    final rows = await ctx.db
        .customSelect('SELECT id, latitude, longitude FROM dive_sites')
        .get();
    expect(rows, hasLength(ctx.plan.sites.length));
    for (final r in rows) {
      expect(r.read<double?>('latitude'), isNotNull);
    }
    expect(
      await countRows(ctx, 'site_site_types'),
      greaterThanOrEqualTo(rows.length),
    );
    for (final t in [
      'site_tags',
      'site_features',
      'site_species',
      'site_shares',
      'site_hides',
      'site_types',
    ]) {
      expect(await countRows(ctx, t), greaterThan(0), reason: t);
    }
  });

  // Issue #2026: the custom platform type adds Training, and a platform site
  // carries that type, so the demo shows the mapping at work.
  test('a site carries the custom platform type, mapped to Training', () async {
    final carried = await ctx.db
        .customSelect(
          'SELECT COUNT(*) AS n FROM site_site_types l '
          'JOIN site_types t ON t.id = l.site_type_id '
          "WHERE t.name = 'Training platform'",
        )
        .getSingle();
    expect(carried.read<int>('n'), greaterThan(0));
    final mapped = await ctx.db
        .customSelect(
          'SELECT COUNT(*) AS n FROM site_type_dive_types m '
          'JOIN site_types t ON t.id = m.site_type_id '
          "WHERE t.name = 'Training platform' AND m.dive_type_id = 'training' "
          'AND m.linked = 1',
        )
        .getSingle();
    expect(mapped.read<int>('n'), 1);
  });

  test(
    'centres, gear notes, tags and the species catalogue are there',
    () async {
      expect(await countRows(ctx, 'dive_centers'), ctx.plan.centers.length);
      // Cylinders and lead at every centre, the regulator where it was
      // rented too.
      final notes = await countRows(ctx, 'dive_center_gear_notes');
      expect(notes, greaterThanOrEqualTo(2 * ctx.plan.centers.length));
      expect(notes, lessThanOrEqualTo(3 * ctx.plan.centers.length));
      // Eight, plus the two buddy tags (issue #5814).
      expect(await countRows(ctx, 'tags'), 10);
      expect(await countRows(ctx, 'species'), greaterThan(600));
    },
  );
}
