import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_tile.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// While the Equipment page is sorted by hose length, a hose row shows its
/// length where the type word sits (issue #2149).
void main() {
  EquipmentItem hose({double? metres = 0.5588}) => EquipmentItem(
    id: 'h',
    name: 'LP hose',
    type: EquipmentType.hose,
    attributes: [
      if (metres != null)
        EquipmentAttribute.curated(
          equipmentId: 'h',
          key: EquipmentAttrKeys.hoseLength,
          valueNum: metres,
        ),
    ],
  );

  Future<void> pump(
    WidgetTester tester,
    Widget tile,
    EquipmentItem item,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
          equipmentComponentsIndexProvider.overrideWith(
            (ref) async => ComponentsIndex.empty,
          ),
          activeEquipmentProvider.overrideWith((ref) async => [item]),
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              const AppSettings(depthUnit: DepthUnit.feet),
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: tile)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // 0.5588 m reads as 22 in for an imperial diver.
  final length = find.textContaining('22');

  testWidgets('detailed tile shows the length in place of Hose', (
    tester,
  ) async {
    final item = hose();
    await pump(
      tester,
      EquipmentListTile(item: item, showHoseLength: true),
      item,
    );
    expect(length, findsOneWidget);
    expect(find.text('Hose'), findsNothing);
  });

  testWidgets('detailed tile shows Hose when not sorted by length', (
    tester,
  ) async {
    final item = hose();
    await pump(tester, EquipmentListTile(item: item), item);
    expect(find.text('Hose'), findsOneWidget);
    expect(length, findsNothing);
  });

  testWidgets('a hose without a length keeps Hose', (tester) async {
    final item = hose(metres: null);
    await pump(
      tester,
      EquipmentListTile(item: item, showHoseLength: true),
      item,
    );
    expect(find.text('Hose'), findsOneWidget);
  });

  testWidgets('compact tile shows the length in place of Hose', (tester) async {
    final item = hose();
    await pump(
      tester,
      EquipmentListTile(
        mode: ListViewMode.compact,
        item: item,
        showHoseLength: true,
      ),
      item,
    );
    expect(length, findsOneWidget);
    expect(find.text('Hose'), findsNothing);
  });

  testWidgets('compact tile shows Hose when not sorted by length', (
    tester,
  ) async {
    final item = hose();
    await pump(
      tester,
      EquipmentListTile(mode: ListViewMode.compact, item: item),
      item,
    );
    expect(find.text('Hose'), findsOneWidget);
    expect(length, findsNothing);
  });
}
