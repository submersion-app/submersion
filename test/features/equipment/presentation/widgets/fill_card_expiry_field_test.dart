import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_attribute_form_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// A fill card's expiry is ahead of today (issue #6093); every other date an
/// item records is a past event and stays capped at today.
void main() {
  Future<CalendarDatePicker> openPicker(
    WidgetTester tester,
    EquipmentType type,
    String key, {
    DateTime? stored,
    ValueChanged<EquipmentAttribute>? onChanged,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(),
        child: SingleChildScrollView(
          child: EquipmentAttributeFormSection(
            type: type,
            values: {
              if (stored != null)
                key: EquipmentAttribute(
                  id: key,
                  equipmentId: 'i',
                  key: key,
                  valueNum: stored.millisecondsSinceEpoch.toDouble(),
                ),
            },
            units: const UnitFormatter(AppSettings()),
            onChanged: onChanged ?? (_) {},
            onCleared: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byKey(ValueKey('attr-field-$key'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    return tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
  }

  testWidgets('a fill card can expire years from now', (tester) async {
    final next = DateTime.utc(DateTime.now().year + 1, 5, 20);
    EquipmentAttribute? saved;
    final picker = await openPicker(
      tester,
      EquipmentType.fillCard,
      EquipmentAttrKeys.expiresOn,
      stored: next,
      onChanged: (a) => saved = a,
    );
    expect(
      picker.lastDate.isAfter(DateTime.now().add(const Duration(days: 3650))),
      isTrue,
    );
    // A stored future date opens on its own month, not on today's.
    expect(picker.initialDate, DateTime(next.year, 5, 20));
    // Picking it again stores the same calendar day, not this device's
    // midnight.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(saved?.valueNum, next.millisecondsSinceEpoch);
  });

  testWidgets('a hydro test still cannot be in the future', (tester) async {
    final picker = await openPicker(
      tester,
      EquipmentType.tank,
      'last_hydro_test',
    );
    expect(picker.lastDate, DateUtils.dateOnly(DateTime.now()));
  });
}
