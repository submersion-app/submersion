import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_list_tile.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Issue #5938: the dive list's Buddy text lists people in the diver's own
/// order of dive roles, as the dive detail's Buddies card does (#5581),
/// rather than in the alphabetical order the repository loads them in.
class _DetailedConfigNotifier extends CardViewConfigNotifier {
  _DetailedConfigNotifier(CardViewConfig config)
    : super.withMode(ListViewMode.detailed) {
    state = config;
  }
}

void main() {
  final epoch = DateTime(2026);
  BuddyWithRole person(String name, String roleId) => BuddyWithRole(
    buddy: Buddy(id: name, name: name, createdAt: epoch, updatedAt: epoch),
    roles: [DiveRole.synthetic(roleId)],
  );
  // Sorted by name, as the repository loads them.
  final dive = Dive(
    id: 'd1',
    diveNumber: 1731,
    dateTime: DateTime(2026, 5, 26, 11, 13),
    maxDepth: 29,
    bottomTime: const Duration(minutes: 53),
    buddies: [
      person('Heidi Williams', DiveRole.otherDiverId),
      person('Jeff Jones', DiveRole.otherDiverId),
      person('Jolene Meyer', DiveRole.buddyId),
      person('Marc Meyer', DiveRole.buddyId),
    ],
  );
  const ranks = {DiveRole.buddyId: 0, DiveRole.otherDiverId: 1};
  const expected = 'Jolene Meyer, Marc Meyer, Heidi Williams, Jeff Jones';

  testWidgets('the detailed card\'s Buddy field follows the role order', (
    tester,
  ) async {
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          diveRoleRanksProvider.overrideWithValue(ranks),
          detailedCardConfigProvider.overrideWith(
            (ref) => _DetailedConfigNotifier(
              CardViewConfig.defaultDetailed().copyWith(
                extraFields: const [DiveField.buddy],
              ),
            ),
          ),
        ],
        child: DiveListTile(
          diveId: dive.id,
          diveNumber: 1731,
          dateTime: dive.dateTime,
          maxDepth: 29,
          duration: const Duration(minutes: 53),
          summary: DiveSummary.fromDive(dive),
          fullDive: dive,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining(expected), findsOneWidget);
  });

  testWidgets('a compact card Buddy slot follows the role order', (
    tester,
  ) async {
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [...base, diveRoleRanksProvider.overrideWithValue(ranks)],
        child: CompactDiveListTile(
          diveId: dive.id,
          diveNumber: 1731,
          dateTime: dive.dateTime,
          summary: DiveSummary.fromDive(dive),
          fullDive: dive,
          titleField: DiveField.buddy,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(expected), findsOneWidget);
  });
}
