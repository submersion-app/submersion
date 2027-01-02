import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/components_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/condition_findings_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/exposure_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_manufacturer_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_clocks_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import '../../../../helpers/global_test_defaults.dart';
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
    expect(find.text('Exceptions added to 1 type'), findsOneWidget);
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

  testWidgets('a twin set is taken over to no type without one', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask.copyWith(type: EquipmentType.tank),
      settingsNotifier: settings(
        EquipmentTypeSections.fromJson('{"tank":{"twinSet":false}}'),
      ),
    );
    await openSheet(tester, EquipmentType.tank.localizedName(l));
    expect(
      tester
          .widget<TextButton>(
            find.byKey(const ValueKey('equipment-type-sections-apply')),
          )
          .onPressed,
      isNull,
    );
  });

  final line = find.text(l.equipment_hiddenSections_message);
  final show = find.byKey(const ValueKey('equipment-hidden-sections-show'));

  testWidgets('the page says that it hides sections, and shows them', (
    tester,
  ) async {
    final notifier = settings(byType);
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    expect(line, findsOneWidget);
    await tester.ensureVisible(show);
    await tester.tap(show);
    await tester.pumpAndSettle();
    expect(find.byType(ServiceClocksCard), findsOneWidget);
    expect(find.byType(ComponentsCard), findsOneWidget);
    expect(line, findsNothing);
    // For this visit only: the choice stands.
    expect(notifier.state.equipmentTypeSections, byType);

    // On the page already, so not on the strip as well.
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AddStrip),
        matching: find.text(l.equipment_serviceClocks_title),
      ),
      findsNothing,
    );
  });

  testWidgets('a section switched off after Show goes at once', (tester) async {
    final notifier = settings(byType);
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    await tester.ensureVisible(show);
    await tester.tap(show);
    await tester.pumpAndSettle();
    expect(line, findsNothing);

    await notifier.changeEquipmentTypeSections(
      (c) => c.withVisibility(
        mask.type,
        EquipmentDetailSectionId.exposure,
        visible: false,
        shared: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExposureCard), findsNothing);
    expect(line, findsOneWidget);
  });

  testWidgets('an entry the shared choice matches can still be dropped', (
    tester,
  ) async {
    final notifier = settings(
      EquipmentTypeSections.fromJson('{"mask":{"components":true}}'),
    );
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    await openSheet(tester, 'Mask');
    await tester.tap(
      find.byKey(const ValueKey('equipment-type-sections-reset')),
    );
    await tester.pumpAndSettle();
    expect(notifier.state.equipmentTypeSections, EquipmentTypeSections.none);
  });

  testWidgets('Show outlives a change for another type', (tester) async {
    final notifier = settings(byType);
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: notifier,
    );
    await tester.ensureVisible(show);
    await tester.tap(show);
    await tester.pumpAndSettle();
    await notifier.changeEquipmentTypeSections(
      (c) => c.withVisibility(
        EquipmentType.regulator,
        EquipmentDetailSectionId.exposure,
        visible: false,
        shared: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ServiceClocksCard), findsOneWidget);
  });

  // Each draws nothing here, so Show would come up empty.
  for (final id in [
    EquipmentDetailSectionId.notes,
    EquipmentDetailSectionId.linkedFiles,
    EquipmentDetailSectionId.manufacturer,
    EquipmentDetailSectionId.condition,
  ]) {
    testWidgets('hidden ${id.name} with nothing in it is not announced', (
      tester,
    ) async {
      await pumpGearPage(
        tester,
        locale: _en,
        item: mask.copyWith(notes: ''),
        settingsNotifier: settings(
          EquipmentTypeSections.fromJson('{"mask":{"${id.name}":false}}'),
        ),
      );
      expect(line, findsNothing);
    });
  }

  // The card shows a linked record's pages only while the item's brand and
  // model still name it.
  for (final (model, announced) in [('Crystal', true), ('Teapot', false)]) {
    testWidgets('hidden manufacturer pages of a linked $model are '
        '${announced ? '' : 'not '}announced', (tester) async {
      final catalogue = EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 11, 27),
          records: const [
            EquipmentCatalogueRecord(
              id: 'apex-crystal',
              manufacturer: 'Apex',
              model: 'Crystal',
              type: EquipmentType.mask,
              links: EquipmentCatalogueLinks(
                product: 'https://example.com/crystal',
              ),
            ),
          ],
        ),
      );
      final item = mask.copyWith(
        notes: '',
        model: model,
        catalogueId: 'apex-crystal',
      );
      await pumpGearPage(
        tester,
        locale: _en,
        item: item,
        settingsNotifier: settings(
          EquipmentTypeSections.fromJson('{"mask":{"manufacturer":false}}'),
        ),
        extraOverrides: [
          equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
        ],
      );
      expect(line, announced ? findsOneWidget : findsNothing);
      expect(manufacturerRecordShown(item, catalogue) != null, announced);
    });
  }

  testWidgets('a hidden note is announced', (tester) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask.copyWith(notes: 'Fogs up'),
      settingsNotifier: settings(
        EquipmentTypeSections.fromJson('{"mask":{"notes":false}}'),
      ),
    );
    expect(line, findsOneWidget);
  });

  testWidgets('a view-only logbook shows, but offers no choice', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: settings(byType),
    );
    expect(show, findsOneWidget);
    expect(
      find.byKey(const ValueKey('equipment-hidden-sections-customize')),
      findsNothing,
    );
  });

  testWidgets('a page that hides nothing says nothing', (tester) async {
    await pumpGearPage(tester, locale: _en, settingsNotifier: settings(byType));
    expect(line, findsNothing);
  });

  testWidgets('the line opens the choice for the type', (tester) async {
    await pumpGearPage(
      tester,
      locale: _en,
      item: mask,
      settingsNotifier: settings(byType),
    );
    final customise = find.byKey(
      const ValueKey('equipment-hidden-sections-customize'),
    );
    await tester.ensureVisible(customise);
    await tester.tap(customise);
    await tester.pumpAndSettle();
    expect(find.text(l.equipment_typeSections_title('Mask')), findsOneWidget);
  });

  group('with Condition hidden', () {
    final noCondition = EquipmentTypeSections.fromJson(
      '{"mask":{"condition":false}}',
    );
    EquipmentFinding finding(
      ConditionSeverity severity, {
      DateTime? dismissedAt,
    }) {
      final evidence = FindingEvidence(
        n: 1,
        windowStart: DateTime(2026),
        windowEnd: DateTime(2026),
      );
      return EquipmentFinding(
        id: 'f1',
        equipmentId: mask.id,
        ruleId: ConditionRuleId.incidentLinked,
        severity: severity,
        evidence: evidence,
        evidenceFingerprint: evidenceFingerprint(evidence),
        engineVersion: 1,
        createdAt: DateTime(2026),
        dismissedAt: dismissedAt,
      );
    }

    Future<void> pump(WidgetTester tester, EquipmentFinding finding) =>
        pumpGearPage(
          tester,
          locale: _en,
          item: mask,
          findings: [finding],
          settingsNotifier: settings(noCondition),
        );
    final note = find.text(l.equipment_hiddenSections_findingShown);

    for (final severity in [
      ConditionSeverity.caution,
      ConditionSeverity.significant,
    ]) {
      testWidgets('an active ${severity.name} finding still shows', (
        tester,
      ) async {
        await pump(tester, finding(severity));
        expect(find.byType(ConditionFindingsCard), findsOneWidget);
        expect(note, findsOneWidget);
        // All there is shows already, so nothing is announced.
        expect(line, findsNothing);
      });
    }

    testWidgets('an active info finding stays hidden', (tester) async {
      await pump(tester, finding(ConditionSeverity.info));
      expect(find.byType(ConditionFindingsCard), findsNothing);
      expect(line, findsOneWidget);
    });

    testWidgets('a dismissed finding stays hidden', (tester) async {
      await pump(
        tester,
        finding(ConditionSeverity.caution, dismissedAt: DateTime(2026, 2)),
      );
      expect(find.byType(ConditionFindingsCard), findsNothing);
    });
  });

  testWidgets('a phone on its side scrolls the whole choice', (tester) async {
    await pumpGearPage(
      tester,
      locale: const Locale('de'),
      item: mask,
      size: const Size(740, 340),
      settingsNotifier: settings(byType),
    );
    await tester.tap(find.byKey(const ValueKey('equipment-detail-overflow')));
    await tester.pumpAndSettle();
    final entry = find.text('Abschnitte für Maske');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final done = find.byKey(const ValueKey('equipment-type-sections-done'));
    await tester.scrollUntilVisible(
      done,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(done);
    await tester.pumpAndSettle();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(done, findsNothing);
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
