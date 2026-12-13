import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/compact_equipment_list_tile.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_avatar.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';

/// The compact equipment card lays out like the compact dive and site cards
/// (issue #5542): the compact frame, no avatar, a one-line semibold name with
/// the type at its end, and the detail with any badge at the end below it.
void main() {
  const plain = EquipmentItem(
    id: 'reg',
    name: 'Apeks XTX50',
    type: EquipmentType.regulator,
  );
  const retired = EquipmentItem(
    id: 'suit',
    name: 'Hollis drysuit',
    type: EquipmentType.drysuit,
    brand: 'Hollis',
    model: 'BTR2',
    status: EquipmentStatus.retired,
  );

  Future<void> pump(WidgetTester tester, EquipmentItem item) async {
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
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CompactEquipmentListTile(item: item, onTap: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('uses the compact frame and no avatar, like a compact site', (
    tester,
  ) async {
    await pump(tester, plain);
    final frame = tester.widget<EntityListItem>(find.byType(EntityListItem));
    expect(frame.layout, EntityListItemLayout.compact);
    expect(find.byType(EquipmentAvatar), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('styles the name like the compact site and dive names', (
    tester,
  ) async {
    await pump(tester, plain);
    final context = tester.element(find.byType(CompactEquipmentListTile));
    final bodyMedium = Theme.of(context).textTheme.bodyMedium!;
    final name = tester.widget<Text>(find.text('Apeks XTX50'));
    expect(name.style!.fontWeight, FontWeight.w600);
    expect(name.style!.fontSize, bodyMedium.fontSize);
    expect(name.maxLines, 1);
  });

  testWidgets('puts the type at the end of the name line', (tester) async {
    await pump(tester, plain);
    final name = tester.getRect(find.text('Apeks XTX50'));
    final type = tester.getRect(find.text('Regulator'));
    expect(type.left, greaterThan(name.right));
    expect(type.center.dy, inInclusiveRange(name.top, name.bottom));
  });

  testWidgets('puts a badge at the end of the line under the name', (
    tester,
  ) async {
    await pump(tester, retired);
    final detail = tester.getRect(find.text('Hollis BTR2'));
    final badge = tester.getRect(find.text('Retired'));
    expect(badge.left, greaterThan(detail.right));
    expect(badge.center.dy, inInclusiveRange(detail.top, detail.bottom));
  });

  testWidgets('reads as one node with every line in it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      find.bySemanticsLabel(
        RegExp(
          'Hollis drysuit[\\s\\S]*Drysuit[\\s\\S]*Hollis BTR2'
          '[\\s\\S]*Retired',
        ),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('reads as a button, like the other compact cards', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Hollis drysuit'))),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });
}
