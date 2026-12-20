import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';

/// The buddy list's sorts keep namesakes in suffix order rather than leaving
/// them tied, which an unstable sort may swap between rebuilds
/// (issue #5795).
void main() {
  Buddy buddy(String name, [String? suffix]) => Buddy(
    id: '$name/$suffix',
    name: name,
    nameSuffix: suffix,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  // Out of order on purpose: a tied sort would keep this order.
  final namesakes = [
    buddy('Ann', 'Zanzibar'),
    buddy('Ann'),
    buddy('Ann', 'Dahab'),
  ];
  const inOrder = ['Ann', 'Ann (Dahab)', 'Ann (Zanzibar)'];

  // Descending is A to Z for a name (see applyBuddyWithDiveCountSorting).
  const aToZ = SortState(
    field: BuddySortField.name,
    direction: SortDirection.descending,
  );

  test('a name sort orders namesakes by suffix', () {
    final sorted = applyBuddyWithDiveCountSorting([
      for (final b in namesakes) BuddyWithDiveCount(buddy: b, diveCount: 0),
    ], aToZ);

    expect(sorted.map((b) => b.buddy.labelWithSuffix), inOrder);
  });

  test('a dive count tie breaks on the name, then the suffix', () {
    final sorted = applyBuddyWithDiveCountSorting(
      [for (final b in namesakes) BuddyWithDiveCount(buddy: b, diveCount: 3)],
      const SortState(
        field: BuddySortField.diveCount,
        direction: SortDirection.descending,
      ),
    );

    expect(sorted.map((b) => b.buddy.labelWithSuffix), inOrder);
  });

  test('the plain buddy sort orders namesakes by suffix too', () {
    expect(
      applyBuddySorting(namesakes, aToZ).map((b) => b.labelWithSuffix),
      inOrder,
    );
  });
}
