import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/condition_finding_text.dart';
import 'package:submersion/features/equipment/presentation/widgets/dense_equipment_list_tile.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// A fill card's line in the gear list says what is left of it (issue
/// #6093).
void main() {
  Future<void> pumpTile(
    WidgetTester tester,
    EquipmentItem item, {
    int used = 0,
    double width = 400,
    bool dense = false,
    Map<String, ConditionBadge> badges = const {},
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
          equipmentComponentsIndexProvider.overrideWith(
            (ref) async => ComponentsIndex.empty,
          ),
          activeEquipmentProvider.overrideWith((ref) async => [item]),
          conditionBadgeProvider.overrideWith((ref) async => badges),
          fillCardUsagesProvider.overrideWith(
            (ref) async => {item.id: FillCardUsage.of(item, usedOnDives: used)},
          ),
        ],
        child: SingleChildScrollView(
          child: dense
              ? DenseEquipmentListTile(item: item)
              : EquipmentListTile(item: item),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  DateTime inDays(int days) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + days);
  }

  testWidgets('what is left, then what matters more', (tester) async {
    for (final (item, used, text) in [
      (fillCard(), 3, '5 of 8 left'),
      (fillCard(capacity: null), 3, '3 used'),
      (fillCard(expires: inDays(12)), 3, 'Expires in 12 days'),
      (fillCard(expires: inDays(60)), 3, '5 of 8 left'),
      (fillCard(expires: inDays(12)), 8, 'Used up'),
      (fillCard(expires: inDays(-12)), 9, 'Used up, 1 over'),
      (fillCard(status: EquipmentStatus.retired), 3, 'Retired · 5 of 8 left'),
      (fillCard(status: EquipmentStatus.retired), 8, 'Retired · Used up'),
      // Not bought yet, so there is nothing to count.
      (fillCard(status: EquipmentStatus.wanted), 0, 'Wanted'),
    ]) {
      await pumpTile(tester, item, used: used);
      expect(find.text(text), findsOneWidget, reason: text);
      expect(find.text('Fill card'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a finding left from when it was other gear is not shown', (
    tester,
  ) async {
    const badges = {
      'c1': (
        severity: ConditionSeverity.significant,
        rule: ConditionRuleId.cellOutputLow,
      ),
    };
    final finding = conditionFindingShortLabel(
      ConditionRuleId.cellOutputLow,
      AppLocalizationsEn(),
    );
    await pumpTile(tester, fillCard(), used: 3, badges: badges);
    expect(find.text(finding), findsNothing);
    expect(find.text('5 of 8 left'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await pumpTile(tester, fillCard(), dense: true, badges: badges);
    expect(find.text(finding), findsNothing);
  });

  testWidgets('its line is not cut short on a phone', (tester) async {
    // The test font is about twice as wide as Roboto, so 500 stands in for
    // a 360 phone; a third of the line, a badge's usual share, still cuts it.
    await pumpTile(tester, fillCard(expires: inDays(12)), width: 500);
    final text = tester.renderObject<RenderParagraph>(
      find.text('Expires in 12 days'),
    );
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('an expired card says when', (tester) async {
    await pumpTile(tester, fillCard(expires: inDays(-2)));
    expect(find.textContaining(RegExp(r'^Expired ')), findsOneWidget);
  });

  testWidgets('a long name and the count fit a small phone', (tester) async {
    await pumpTile(
      tester,
      fillCard(name: 'The Extremely Long Dive Shop Nitrox Card', capacity: 100),
      used: 12,
      width: 320,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('88 of 100 left'), findsOneWidget);
  });
}
