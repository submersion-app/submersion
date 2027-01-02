import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/presentation/widgets/components_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_clocks_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// One type of gear shows other sections than the rest (issue #4185), chosen
/// from an item's own menu.
const _en = Locale('en');

void main() {
  final l = AppLocalizationsEn();
  final mask = apex.copyWith(type: EquipmentType.mask);
  final byType = EquipmentTypeSections.fromJson(
    '{"mask":{"serviceClocks":false,"components":false}}',
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  MockSettingsNotifier settings([EquipmentTypeSections? sections]) =>
      MockSettingsNotifier(
        AppSettings(
          hasAcceptedPlanningDisclaimer: true,
          equipmentTypeSections: sections ?? EquipmentTypeSections.none,
        ),
      );

  Future<void> openSheet(WidgetTester tester, String type) async {
    await tester.tap(find.byKey(const ValueKey('equipment-detail-overflow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.equipment_typeSections_title(type)));
    await tester.pumpAndSettle();
  }

  Finder tile(EquipmentDetailSectionId id) =>
      find.byKey(ValueKey('equipment-type-section-${id.name}'));

  testWidgets('a mask goes without the sections hidden for masks', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: settings(byType),
    );
    expect(find.byType(ServiceClocksCard), findsNothing);
    expect(find.byType(ComponentsCard), findsNothing);
  });

  testWidgets('a regulator keeps them', (tester) async {
    await pumpGearPage(tester, locale: _en, settingsNotifier: settings(byType));
    expect(find.byType(ServiceClocksCard), findsOneWidget);
    expect(find.byType(ComponentsCard), findsOneWidget);
  });

  testWidgets('a section hidden for the type waits on the add strip', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: settings(byType),
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AddStrip),
        matching: find.text(l.equipment_serviceClocks_title),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the menu hides a section for the type, and brings it back', (
    tester,
  ) async {
    final notifier = settings();
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    expect(find.byType(ServiceClocksCard), findsOneWidget);

    await openSheet(tester, 'Mask');
    // Sections a mask cannot have are not offered.
    expect(tile(EquipmentDetailSectionId.twinSet), findsNothing);

    final clocks = tile(EquipmentDetailSectionId.serviceClocks);
    await tester.scrollUntilVisible(
      clocks,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(clocks);
    await tester.pumpAndSettle();
    expect(find.text(l.equipment_typeSections_differs), findsOneWidget);
    expect(notifier.state.equipmentTypeSections.sectionsOf(mask.type), {
      EquipmentDetailSectionId.serviceClocks: false,
    });

    await tester.tap(
      find.byKey(const ValueKey('equipment-type-sections-reset')),
    );
    await tester.pumpAndSettle();
    expect(notifier.state.equipmentTypeSections, EquipmentTypeSections.none);

    await tester.tap(
      find.byKey(const ValueKey('equipment-type-sections-done')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ServiceClocksCard), findsOneWidget);
  });

  testWidgets('the choice is taken over to other types', (tester) async {
    final notifier = settings(byType);
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    await openSheet(tester, 'Mask');
    await tester.tap(
      find.byKey(const ValueKey('equipment-type-sections-apply')),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('equipment-type-picker-search')),
      'snorkel',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snorkel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('equipment-type-picker-done')));
    await tester.pumpAndSettle();

    final saved = notifier.state.equipmentTypeSections;
    expect(
      saved.sectionsOf(EquipmentType.snorkel),
      saved.sectionsOf(EquipmentType.mask),
    );
    expect(find.text('Applied to 1 type'), findsOneWidget);
  });

  testWidgets('nothing to reset or take over while nothing differs', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: settings(),
    );
    await openSheet(tester, 'Mask');
    for (final key in ['reset', 'apply']) {
      expect(
        tester
            .widget<TextButton>(
              find.byKey(ValueKey('equipment-type-sections-$key')),
            )
            .onPressed,
        isNull,
      );
    }
  });

  for (final width in [360.0, 1400.0]) {
    testWidgets('the choice fits a $width wide window', (tester) async {
      await pumpGearPage(
        tester,
        locale: const Locale('de'),
        item: mask,
        size: Size(width, 760),
        settingsNotifier: settings(byType),
      );
      await tester.tap(find.byKey(const ValueKey('equipment-detail-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abschnitte für Maske'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tile(EquipmentDetailSectionId.details), findsOneWidget);
    });
  }
}
