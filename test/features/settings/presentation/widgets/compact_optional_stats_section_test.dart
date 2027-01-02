import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/features/dive_log/domain/entities/view_field_config.dart';
import 'package:submersion/features/settings/presentation/widgets/compact_optional_stats_section.dart';

import '../../../../helpers/test_app.dart';

void main() {
  Future<List<DiveField?>> offered(
    WidgetTester tester,
    CardViewConfig config,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: CompactOptionalStatsSection(
          config: config,
          onChanged: (_, _) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final menu = tester.widget<DropdownButton<DiveField?>>(
      find.byKey(const ValueKey('compact-optional-stat3')),
    );
    return [for (final item in menu.items!) item.value];
  }

  testWidgets('the menus leave out fields no dive can fill', (tester) async {
    final fields = await offered(tester, CardViewConfig.defaultCompact());

    expect(fields.first, isNull);
    expect(fields.skip(1), [
      for (final field in DiveField.values)
        if (!DiveField.neverFilledFields.contains(field)) field,
    ]);
  });

  // A dropdown fails on a value it does not list, and a layout from another
  // version may hold one.
  testWidgets('a field already saved in the slot stays in its menu', (
    tester,
  ) async {
    final config = CardViewConfig.defaultCompact();
    final fields = await offered(
      tester,
      config.copyWith(
        slots: [
          ...config.slots,
          const CardSlotConfig(
            slotId: CardViewConfig.stat3SlotId,
            field: DiveField.cnsEnd,
          ),
        ],
      ),
    );

    expect(fields, contains(DiveField.cnsEnd));
    expect(fields, isNot(contains(DiveField.otu)));
  });
}
