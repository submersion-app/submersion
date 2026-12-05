import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A dive's own cost (issue #5286) round-trips through the repository and
/// can be cleared.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  test('cost and currency are stored, read and cleared', () async {
    final repository = DiveRepository();
    final created = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(
        id: '',
        cost: 45,
        costCurrency: 'EUR',
      ),
    );
    final read = await repository.getDiveById(created.id);
    expect(read!.cost, 45);
    expect(read.costCurrency, 'EUR');

    await repository.updateDive(
      read.copyWith(clearCost: true, clearCostCurrency: true),
    );
    final cleared = await repository.getDiveById(created.id);
    expect(cleared!.cost, isNull);
    expect(cleared.costCurrency, isNull);
  });
}
