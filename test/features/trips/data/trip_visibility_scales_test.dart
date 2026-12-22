import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/trip_visibility_scales.dart';

import '../../../helpers/test_database.dart';

/// Reading trip visibility scales from the database (issue #5543): a
/// trip's own, else its valid parent's, by the side-trip rule.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> insert(
    String id, {
    String? parent,
    String? scale,
    double? excellent,
    double? good,
    double? moderate,
  }) => DatabaseService.instance.database.customStatement(
    'INSERT INTO trips (id, name, start_date, end_date, parent_trip_id, '
    'visibility_scale, visibility_excellent_m, visibility_good_m, '
    'visibility_moderate_m, created_at, updated_at) '
    'VALUES (?, ?, 0, 0, ?, ?, ?, ?, ?, 0, 0)',
    [id, id, parent, scale, excellent, good, moderate],
  );

  Future<Map<String, VisibilityScale>> read(List<String> ids) =>
      readTripVisibilityScales(DatabaseService.instance.database, ids);

  test('a trip reads its own scale; one with none is absent', () async {
    await insert('red', scale: 'tropical');
    await insert('home');
    expect(await read(['red', 'home']), {'red': VisibilityScale.tropical});
  });

  test('custom thresholds resolve; broken ones count as none', () async {
    await insert(
      'sound',
      scale: 'custom',
      excellent: 8,
      good: 4,
      moderate: 1.5,
    );
    await insert('half', scale: 'custom', excellent: 8, moderate: 1.5);
    expect(await read(['sound', 'half']), {
      'sound': const VisibilityScale(
        excellentAtOrAboveM: 8,
        goodAtOrAboveM: 4,
        moderateAtOrAboveM: 1.5,
      ),
    });
  });

  test('a side trip with none inherits its parent', () async {
    await insert('red', scale: 'tropical');
    await insert('dahab', parent: 'red');
    expect(await read(['dahab']), {'dahab': VisibilityScale.tropical});
  });

  test('a side trip with its own scale keeps it', () async {
    await insert('red', scale: 'tropical');
    await insert('lake', parent: 'red', scale: 'coldWater');
    expect(await read(['lake']), {'lake': VisibilityScale.coldWater});
  });

  test('an invalid parent link lends nothing', () async {
    await insert('top', scale: 'tropical');
    // A parent that is itself a side trip: two deep after a sync merge.
    await insert('middle', parent: 'top', scale: 'temperate');
    await insert('deep', parent: 'middle');
    // A parent deleted on another device, and a link to itself.
    await insert('orphan', parent: 'gone');
    await insert('self', parent: 'self', scale: null);
    expect(await read(['deep', 'orphan', 'self']), isEmpty);
  });

  test('more ids than one query chunk', () async {
    await insert('red', scale: 'tropical');
    final ids = [for (var i = 0; i < 1200; i++) 'side$i'];
    for (final id in ids) {
      await insert(id, parent: 'red');
    }
    final scales = await read(ids);
    expect(scales, hasLength(1200));
    expect(scales.values.toSet(), {VisibilityScale.tropical});
  });

  test('the app database wrapper reads the same', () async {
    await insert('red', scale: 'tropical');
    expect(await readTripVisibilityScalesFor(['red']), {
      'red': VisibilityScale.tropical,
    });
  });
}
