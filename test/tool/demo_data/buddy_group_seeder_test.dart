import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';
import '../../../tool/demo_data/src/seeders/buddy_group_seeder.dart';
import '../../../tool/demo_data/src/seeders/diver_seeder.dart';
import '../../../tool/demo_data/src/seeders/places_seeder.dart';
import '../../../tool/demo_data/src/seeders/seed_context.dart';
import 'seed_harness.dart';

/// Demo mode shows buddy groups and buddy tags (issue #5814): a dive
/// centre's staff, a club, and buddies tagged by what they do.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DemoSeedContext ctx;

  setUpAll(() async {
    ctx = await seedContext();
    await DiverSeeder().seed(ctx);
    await PlacesSeeder().seed(ctx);
    await BuddyGroupSeeder().seed(ctx);
  });

  tearDownAll(tearDownTestDatabase);

  test('a shop group and a club, each with members', () async {
    final groups = await ctx.db
        .customSelect(
          'SELECT g.id, g.dive_center_id, COUNT(m.id) AS n '
          'FROM buddy_groups g LEFT JOIN buddy_group_members m '
          'ON m.group_id = g.id GROUP BY g.id',
        )
        .get();
    expect(groups, hasLength(2));
    expect(groups.where((g) => g.read<String?>('dive_center_id') != null), [
      isNotNull,
    ]);
    for (final g in groups) {
      expect(g.read<int>('n'), greaterThan(0));
    }
  });

  test('two buddy tags, each on a buddy', () async {
    expect(
      await ctx.db
          .customSelect('SELECT id FROM tags WHERE applies_to_buddies = 1')
          .get(),
      hasLength(2),
    );
    expect(await countRows(ctx, 'buddy_tags'), greaterThanOrEqualTo(2));
  });
}
