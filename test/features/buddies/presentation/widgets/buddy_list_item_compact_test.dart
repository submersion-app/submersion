import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_item.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/providers/entity_card_config_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../helpers/fake_buddy_list_notifier.dart';
import '../../../../helpers/record_chevron_expectations.dart';

const _config = EntityCardViewConfig<BuddyField>(
  slots: [
    EntityCardSlotConfig(slotId: 'title', field: BuddyField.buddyName),
    EntityCardSlotConfig(
      slotId: 'subtitle',
      field: BuddyField.certificationLevel,
    ),
    EntityCardSlotConfig(slotId: 'stat1', field: BuddyField.diveCount),
    EntityCardSlotConfig(slotId: 'stat2', field: BuddyField.lastDive),
  ],
);

Future<List<dynamic>> _overrides() async => [
  ...await getBaseOverrides(),
  buddyCompactCardConfigProvider.overrideWith(
    (ref) => EntityCardConfigNotifier<BuddyField>(
      defaultConfig: _config,
      fieldFromName: BuddyFieldAdapter.instance.fieldFromName,
    ),
  ),
];

final _entry = BuddyWithDiveCount(
  buddy: Buddy(
    id: 'b1',
    name: 'Ken Sato',
    certificationLevel: CertificationLevel.advancedOpenWater.name,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  diveCount: 7,
  lastDiveAt: DateTime(2024, 3, 5),
);

void main() {
  testWidgets('renders two lines from the compact config', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: await _overrides(),
        locale: const Locale('en'),
        child: BuddyListItem(
          mode: ListViewMode.compact,
          entry: _entry,
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Ken Sato'), findsOneWidget);
    expect(find.text('Advanced Open Water'), findsOneWidget);
    expect(find.text('7 dives'), findsOneWidget);
    expect(find.byIcon(Icons.history), findsOneWidget);
    // Every row leads with a picture now, compact included (#5542).
    expect(find.byType(CircleAvatar), findsOneWidget);
  });

  testWidgets('shows a checkbox in selection mode', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: await _overrides(),
        child: BuddyListItem(
          entry: _entry,
          mode: ListViewMode.compact,
          isSelectionMode: true,
          isChecked: true,
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(Checkbox), findsOneWidget);
  });

  group('favorite star (issue #1336)', () {
    testWidgets('shows a filled star for a favorite buddy', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: await _overrides(),
          child: BuddyListItem(
            mode: ListViewMode.compact,
            entry: BuddyWithDiveCount(
              buddy: _entry.buddy.copyWith(isFavorite: true),
              diveCount: _entry.diveCount,
            ),
            onTap: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.star_border), findsNothing);
    });

    testWidgets(
      'tapping the star makes the buddy a favourite and stays on the list (issue #5298)',
      (tester) async {
        final notifier = FakeBuddyListNotifier();
        var rowTaps = 0;
        await tester.pumpWidget(
          testApp(
            overrides: [
              ...await _overrides(),
              buddyListNotifierProvider.overrideWith((ref) => notifier),
            ],
            child: BuddyListItem(
              mode: ListViewMode.compact,
              entry: _entry,
              onTap: () => rowTaps++,
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byIcon(Icons.star_border));
        await tester.pump();

        // The star saves at once, locked or not, and the tap is not the
        // row's (issue #5298).
        expect(notifier.favoriteWrites.single.$2, isTrue);
        expect(rowTaps, 0);
      },
    );
  });

  testWidgets('chevron ends one card padding from the edge (#4639)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: await _overrides(),
        locale: const Locale('en'),
        child: BuddyListItem(
          mode: ListViewMode.compact,
          entry: _entry,
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    expectChevronAtEndPadding(
      tester,
      bounds: tester.getRect(find.byType(EntityListItem)),
      padding: Spacing.s16,
    );
  });
}
