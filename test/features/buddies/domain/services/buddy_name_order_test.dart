import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/buddy_name_order.dart';

/// Buddies order by name, and namesakes by their name suffix, so two people
/// called Ann keep one order however a sort runs (issue #5795).
void main() {
  Buddy buddy(String name, [String? suffix]) => Buddy(
    id: '$name/$suffix',
    name: name,
    nameSuffix: suffix,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  int compare(String a, String b) => a.compareTo(b);

  test('namesakes order by suffix, the one without first', () {
    final sorted = [
      buddy('Ann', 'Zanzibar'),
      buddy('Ann'),
      buddy('Ann', 'Dahab'),
    ]..sort((a, b) => compareBuddyNames(a, b, compare));

    expect(sorted.map((b) => b.labelWithSuffix), [
      'Ann',
      'Ann (Dahab)',
      'Ann (Zanzibar)',
    ]);
  });

  test('different names order by name alone', () {
    expect(
      compareBuddyNames(buddy('Ann', 'Zed'), buddy('Bob'), compare),
      lessThan(0),
    );
    expect(
      compareBuddyNames(buddy('Bob'), buddy('Ann', 'Zed'), compare),
      greaterThan(0),
    );
  });

  test('the same name and suffix compare equal', () {
    expect(
      compareBuddyNames(buddy('Ann', 'Dahab'), buddy('Ann', 'Dahab'), compare),
      0,
    );
  });
}
