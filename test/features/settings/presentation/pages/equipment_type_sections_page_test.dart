import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_detail_sections_page.dart';
import 'package:submersion/features/settings/presentation/pages/equipment_type_sections_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The settings side of the sections per type (issue #4185): the row on the
/// shared page, and the page that lists the types that differ.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<MockSettingsNotifier> pump(
    WidgetTester tester, {
    EquipmentTypeSections byType = EquipmentTypeSections.none,
    EquipmentDetailSectionId? hiddenForAll,
    String at = '/settings/equipment-detail-sections',
  }) async {
    final notifier = MockSettingsNotifier(
      AppSettings(
        equipmentTypeSections: byType,
        equipmentDetailSections: [
          for (final s in EquipmentDetailSectionConfig.defaultSections)
            s.copyWith(visible: s.id != hiddenForAll),
        ],
      ),
    );
    final overrides = await getBaseOverrides(settingsNotifier: notifier);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: GoRouter(
            initialLocation: at,
            routes: [
              GoRoute(
                path: '/settings/equipment-detail-sections',
                builder: (_, _) => const EquipmentDetailSectionsPage(),
                routes: [
                  GoRoute(
                    path: 'types',
                    builder: (_, _) => const EquipmentTypeSectionsPage(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return notifier;
  }

  final entry = find.byKey(const ValueKey('equipment-type-sections-entry'));
  const types = '/settings/equipment-detail-sections/types';

  testWidgets('the shared page says when no type differs', (tester) async {
    await pump(tester);
    expect(
      find.descendant(of: entry, matching: find.text('No exceptions')),
      findsOneWidget,
    );
  });

  testWidgets('the shared page names the types and leads to them', (
    tester,
  ) async {
    await pump(
      tester,
      hiddenForAll: EquipmentDetailSectionId.exposure,
      byType: EquipmentTypeSections.fromJson(
        '{"snorkel":{"components":false},'
        '"mask":{"components":false,"serviceClocks":false,"exposure":true}}',
      ),
    );
    expect(
      find.descendant(of: entry, matching: find.text('Mask, Snorkel')),
      findsOneWidget,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('2 hidden · 1 shown'), findsOneWidget);
    expect(find.text('1 hidden'), findsOneWidget);
  });

  testWidgets('every type differing stays within the row', (tester) async {
    await pump(
      tester,
      byType: EquipmentTypeSections.none.copied(
        sections: {EquipmentDetailSectionId.notes: false},
        targets: EquipmentType.values,
        offered: (_, _) => true,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(entry).height, lessThan(120));
  });

  testWidgets('a type opens its own choice', (tester) async {
    final notifier = await pump(
      tester,
      at: types,
      byType: EquipmentTypeSections.fromJson('{"mask":{"details":false}}'),
    );
    await tester.tap(find.text('Mask'));
    await tester.pumpAndSettle();
    expect(find.text('Sections for Mask'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('equipment-type-section-details')),
    );
    await tester.pumpAndSettle();
    expect(notifier.state.equipmentTypeSections, EquipmentTypeSections.none);
  });

  testWidgets('a type can be chosen here', (tester) async {
    await pump(tester, at: types);
    await tester.tap(
      find.byKey(const ValueKey('equipment-type-sections-choose')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('equipment-type-picker-search')),
      'snorkel',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snorkel').last);
    await tester.pumpAndSettle();
    expect(find.text('Sections for Snorkel'), findsOneWidget);
  });

  testWidgets('without exceptions the page says so', (tester) async {
    await pump(tester, at: types);
    expect(find.text('No exceptions'), findsOneWidget);
  });

  testWidgets('a type the shared choice has caught up with is not listed', (
    tester,
  ) async {
    await pump(
      tester,
      at: types,
      byType: EquipmentTypeSections.fromJson('{"mask":{"details":true}}'),
    );
    expect(find.text('Mask'), findsNothing);
    expect(find.text('No exceptions'), findsOneWidget);
  });

  testWidgets('the sharing history counts only with several profiles', (
    tester,
  ) async {
    await pump(
      tester,
      at: types,
      byType: EquipmentTypeSections.fromJson(
        '{"mask":{"details":false,"sharingHistory":false}}',
      ),
    );
    expect(find.text('1 hidden'), findsOneWidget);
  });

  testWidgets('the head scrolls away on a low screen', (tester) async {
    tester.view.physicalSize = const Size(740, 340);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(entry.hitTestable(), findsNothing);
  });
}
