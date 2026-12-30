import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

void main() {
  Future<DiveNeighbors> neighborsFor(List<String> ids, String id) async {
    final container = ProviderContainer(
      overrides: [orderedDiveIdsProvider.overrideWith((ref) async => ids)],
    );
    addTearDown(container.dispose);
    await container.read(orderedDiveIdsProvider.future);
    return container.read(diveNeighborsProvider(id));
  }

  test('middle item has both neighbors', () async {
    expect(await neighborsFor(['a', 'b', 'c'], 'b'), (
      previousId: 'a',
      nextId: 'c',
    ));
  });

  test('first item has no previous', () async {
    expect(await neighborsFor(['a', 'b', 'c'], 'a'), (
      previousId: null,
      nextId: 'b',
    ));
  });

  test('last item has no next', () async {
    expect(await neighborsFor(['a', 'b', 'c'], 'c'), (
      previousId: 'b',
      nextId: null,
    ));
  });

  test('id not in list has no neighbors', () async {
    expect(await neighborsFor(['a', 'b', 'c'], 'z'), (
      previousId: null,
      nextId: null,
    ));
  });

  test('single item has no neighbors', () async {
    expect(await neighborsFor(['only'], 'only'), (
      previousId: null,
      nextId: null,
    ));
  });

  /// Left of the dive is older and right is newer by date or number, whichever
  /// way the list is sorted (issue #6321).
  group('order', () {
    setUp(() async {
      await setUpTestDatabase();
      final dives = DiveRepository();
      for (final (id, day, number, depth) in [
        ('old', 1, 1, 30.0),
        ('mid', 2, 2, 10.0),
        ('new', 3, 3, 20.0),
      ]) {
        await dives.createDive(
          Dive(
            id: id,
            dateTime: DateTime.utc(2026, 3, day, 9),
            diveNumber: number,
            maxDepth: depth,
          ),
        );
      }
    });
    tearDown(tearDownTestDatabase);

    Future<List<String>> idsFor(
      DiveSortField field,
      SortDirection direction,
    ) async {
      final container = ProviderContainer(
        overrides: [
          ...await getBaseOverrides(),
          diveSortProvider.overrideWith(
            (ref) => SortState(field: field, direction: direction),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(orderedDiveIdsProvider, (_, _) {});
      addTearDown(sub.close);
      return container.read(orderedDiveIdsProvider.future);
    }

    for (final field in [DiveSortField.date, DiveSortField.diveNumber]) {
      for (final direction in SortDirection.values) {
        test('oldest to newest by ${field.name} ${direction.name}', () async {
          expect(await idsFor(field, direction), ['old', 'mid', 'new']);
        });
      }
    }

    test('dives with and without a number step by age, either way', () async {
      final dives = DiveRepository();
      for (final (id, day) in [('u1', 2), ('u2', 6), ('u3', 7)]) {
        await dives.createDive(
          Dive(id: id, dateTime: DateTime.utc(2026, 3, day, 12)),
        );
      }
      await DatabaseService.instance.database.customStatement(
        "UPDATE dives SET dive_number = NULL WHERE id LIKE 'u%'",
      );
      for (final direction in SortDirection.values) {
        expect(await idsFor(DiveSortField.diveNumber, direction), [
          'old',
          'mid',
          'u1',
          'new',
          'u2',
          'u3',
        ]);
      }
    });

    test('any other sort follows the list', () async {
      expect(await idsFor(DiveSortField.depth, SortDirection.descending), [
        'old',
        'new',
        'mid',
      ]);
      expect(await idsFor(DiveSortField.depth, SortDirection.ascending), [
        'mid',
        'new',
        'old',
      ]);
    });
  });
}
