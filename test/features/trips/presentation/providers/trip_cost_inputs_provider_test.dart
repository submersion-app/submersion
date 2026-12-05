import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The Costs tab counts logged dives as the spending report does: planned
/// dives and open drafts are left out, with their own costs (issue #5286).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  test('planned dives and open drafts are not logged dives', () async {
    Dive dive(String id, {bool planned = false, bool draft = false}) =>
        createTestDiveWithBottomTime().copyWith(
          id: id,
          isPlanned: planned,
          isDraft: draft,
          cost: 45,
          costCurrency: 'EUR',
        );
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        divesForTripProvider('t1').overrideWith(
          (ref) async => [
            dive('logged'),
            dive('plan', planned: true),
            dive('draft', draft: true),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    final inputs = await container.read(tripCostInputsProvider('t1').future);
    expect(inputs.loggedDives, 1);
    expect(inputs.diveCosts.map((d) => d.diveId), ['logged']);
  });
}
