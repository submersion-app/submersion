import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_color_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_attribute_form_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The DIN thread field shows only while the Connection being edited is DIN
/// (issue #5808), and keeps its value while it is hidden.
void main() {
  const threadField = ValueKey('attr-field-din_thread');
  const connectionField = ValueKey('attr-field-connection');

  EquipmentAttribute curated(String key, String value) =>
      EquipmentAttribute.curated(equipmentId: '', key: key, valueText: value);

  /// Pumps a first stage's spec section that holds its values the way the
  /// Details editor does: a pick sets the value, a cleared field drops it.
  Future<void> pumpEditable(
    WidgetTester tester,
    Map<String, EquipmentAttribute> initial,
  ) async {
    final values = {...initial};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          equipmentGearColorsProvider.overrideWith(
            (ref) => Future.value(const <String>[]),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: EquipmentAttributeFormSection(
                  type: EquipmentType.firstStage,
                  values: Map.of(values),
                  units: const UnitFormatter(AppSettings()),
                  onChanged: (a) => setState(() => values[a.key] = a),
                  onCleared: (k) => setState(() => values.remove(k)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickConnection(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(connectionField));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('the DIN thread field shows only while connection is din', (
    tester,
  ) async {
    await pumpEditable(tester, {'connection': curated('connection', 'yoke')});
    expect(find.byKey(threadField), findsNothing);

    await pumpEditable(tester, {'connection': curated('connection', 'din')});
    expect(find.byKey(threadField), findsOneWidget);

    await pumpEditable(tester, const {});
    expect(find.byKey(threadField), findsNothing);
  });

  testWidgets('switching connection back to din keeps the chosen thread', (
    tester,
  ) async {
    await pumpEditable(tester, {
      'connection': curated('connection', 'din'),
      'din_thread': curated('din_thread', 'm26x2'),
    });
    expect(find.text('M26\u00d72 (nitrox/O2)'), findsOneWidget);

    await pickConnection(tester, 'Yoke (INT)');
    expect(find.byKey(threadField), findsNothing);

    await pickConnection(tester, 'DIN');
    expect(find.byKey(threadField), findsOneWidget);
    expect(find.text('M26\u00d72 (nitrox/O2)'), findsOneWidget);
  });

  testWidgets('an unknown stored thread shows no value', (tester) async {
    await pumpEditable(tester, {
      'connection': curated('connection', 'din'),
      'din_thread': curated('din_thread', 'm26'),
    });

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(of: find.byKey(threadField), matching: find.text('m26')),
      findsNothing,
    );
    expect(find.byKey(threadField), findsOneWidget);
  });
}
