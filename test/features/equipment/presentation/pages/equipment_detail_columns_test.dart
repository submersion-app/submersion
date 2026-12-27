import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/service_clock_snapshot_provider.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_header_figures.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_location_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/exposure_card.dart';
import 'package:submersion/features/gear_passports/presentation/widgets/gear_passport_entry_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_clocks_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_ar.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// A wide gear item page shows a main column and a side rail (issue #6209):
/// the rail from a content width of 760, each card in its own column, and
/// nothing moving between them.
const _en = Locale('en');

/// The page pads its content by 16 on each side.
const _narrow = Size(791, 2400);
const _wide = Size(792, 2400);

void main() {
  final l = AppLocalizationsEn();
  final details = l.equipment_detail_detailsTitle;
  final location = l.equipment_location_card_title;

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  MockSettingsNotifier settingsWith(
    List<EquipmentDetailSectionConfig> sections,
  ) => MockSettingsNotifier(
    AppSettings(
      hasAcceptedPlanningDisclaimer: true,
      equipmentDetailSections: sections,
    ),
  );

  List<EquipmentDetailSectionConfig> without(
    Set<EquipmentDetailSectionId> ids,
  ) => [
    for (final s in EquipmentDetailSectionConfig.defaultSections)
      ids.contains(s.id) ? s.copyWith(visible: false) : s,
  ];

  Rect cardOf(WidgetTester tester, String title) => tester.getRect(
    find
        .ancestor(of: find.text(title).first, matching: find.byType(Card))
        .first,
  );

  testWidgets('one column below a content width of 760', (tester) async {
    await pumpGearPage(tester, locale: _en, size: _narrow);

    final detailsCard = cardOf(tester, details);
    final locationCard = tester.getRect(find.byType(EquipmentLocationCard));
    expect(locationCard.top, greaterThan(detailsCard.bottom));
    expect(locationCard.left, detailsCard.left);
  });

  testWidgets('two columns from a content width of 760', (tester) async {
    await pumpGearPage(tester, locale: _en, size: _wide);

    final detailsCard = cardOf(tester, details);
    final locationCard = tester.getRect(find.byType(EquipmentLocationCard));
    expect(locationCard.left, greaterThan(detailsCard.right));
    expect(locationCard.width, 320);
    // 760 of content less the rail and the 16 between the columns.
    expect(detailsCard.width, 424);
    expect(locationCard.right, 792 - 16);
  });

  testWidgets('both columns start level under the header', (tester) async {
    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      settingsNotifier: settingsWith(
        // Location leads the rail, Details the main column.
        [
          const EquipmentDetailSectionConfig(
            id: EquipmentDetailSectionId.location,
            visible: true,
          ),
          for (final s in EquipmentDetailSectionConfig.defaultSections)
            if (s.id != EquipmentDetailSectionId.location) s,
        ],
      ),
    );

    expect(
      tester.getRect(find.byType(EquipmentLocationCard)).top,
      cardOf(tester, details).top,
    );
  });

  testWidgets('the saved order holds inside each column', (tester) async {
    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      settingsNotifier: settingsWith([
        const EquipmentDetailSectionConfig(
          id: EquipmentDetailSectionId.exposure,
          visible: true,
        ),
        for (final s in EquipmentDetailSectionConfig.defaultSections)
          if (s.id != EquipmentDetailSectionId.exposure) s,
      ]),
    );

    final exposure = tester.getRect(find.byType(ExposureCard));
    final locationCard = tester.getRect(find.byType(EquipmentLocationCard));
    expect(exposure.bottom, lessThan(locationCard.top));
    expect(exposure.left, locationCard.left);
  });

  testWidgets('no rail for self-hiding cards alone', (tester) async {
    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      settingsNotifier: settingsWith(
        without({
          EquipmentDetailSectionId.serviceClocks,
          EquipmentDetailSectionId.location,
          EquipmentDetailSectionId.passport,
          EquipmentDetailSectionId.firmware,
          EquipmentDetailSectionId.exposure,
        }),
      ),
    );

    expect(cardOf(tester, details).width, 760);
  });

  testWidgets('a card brought in from the strip joins its own column', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      settingsNotifier: settingsWith(
        without({EquipmentDetailSectionId.location}),
      ),
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AddStrip), matching: find.text(location)),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text(location).first).dx,
      greaterThan(cardOf(tester, details).right),
    );
  });

  testWidgets('a card keeps its element across the breakpoint', (tester) async {
    await pumpGearPage(tester, locale: _en, size: _wide);
    final before = tester.element(find.byType(ExposureCard));

    // The harness resets the view too; this file's own resize does as well.
    addTearDown(tester.view.reset);
    tester.view.physicalSize = _narrow;
    await tester.pumpAndSettle();

    expect(tester.element(find.byType(ExposureCard)), same(before));
    expect(
      tester.getRect(find.byType(EquipmentLocationCard)).left,
      cardOf(tester, details).left,
    );
  });

  // Unlocked, the page marks what it calculates with a word on the block's
  // top edge: it must not lie over the figures it marks.
  for (final size in [_wide, const Size(600, 2400)]) {
    testWidgets('the Calculated word clears the header figures at '
        '${size.width.round()}', (tester) async {
      await pumpGearPage(tester, locale: _en, size: size, openUnlocked: true);

      final figures = find.byType(EquipmentHeaderFigures);
      final word = tester.getRect(
        find.descendant(
          of: figures,
          matching: find.text(l.recordEdit_calculated),
        ),
      );
      final value = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('equipment-figure-dives')),
          matching: find.text('0'),
        ),
      );
      expect(word.bottom, lessThanOrEqualTo(value.top));
    });
  }

  // A new item's cards are open editors: the location and service clock
  // editors work at the rail's narrowest and widest.
  for (final size in [_wide, const Size(1280, 2400)]) {
    testWidgets('a new item lays out in two columns at '
        '${size.width.round()}', (tester) async {
      await pumpNewGearItemPage(tester, size: size);

      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text(location).first).dx,
        greaterThan(cardOf(tester, details).right),
      );
    });
  }

  testWidgets('in the narrowest rail the passport card puts its button under '
      'its text', (tester) async {
    await pumpGearPage(tester, locale: _en, size: _wide);

    final title = tester.getRect(find.text(l.gearPassport_title));
    final button = tester.getRect(find.text(l.passport_open));
    // The title has the row beside the code to itself: one line, where a
    // button beside it left it a few pixels and a letter to a line.
    expect(title.height, lessThan(30));
    expect(button.top, greaterThanOrEqualTo(title.bottom));
    expect(
      button.right,
      lessThanOrEqualTo(
        tester.getRect(find.byType(GearPassportEntryCard)).right,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('service clocks with verdicts fit the narrowest rail', (
    tester,
  ) async {
    final t0 = DateTime(2025);
    ServiceKind kind(String id, String name) => ServiceKind(
      id: id,
      name: name,
      applicableTypes: const [EquipmentType.regulator],
      defaultIntervalDays: 365,
      autoAttach: true,
      isBuiltIn: true,
      createdAt: t0,
      updatedAt: t0,
    );
    final kinds = [
      kind('annual', 'Annual service and first stage overhaul'),
      kind('ip', 'Intermediate pressure check'),
    ];
    ServiceSchedule sched(String kindId) => ServiceSchedule(
      id: 's-$kindId',
      equipmentId: apex.id,
      serviceKindId: kindId,
      createdAt: t0,
      updatedAt: t0,
    );
    ServiceClockStatus status(
      ServiceKind kind,
      ServiceClockSeverity severity,
      DateTime due,
    ) => ServiceClockStatus(
      schedule: sched(kind.id),
      kind: kind,
      anchor: t0,
      dueDate: due,
      severity: severity,
      now: DateTime(2026, 7, 16),
    );

    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      extraOverrides: [
        allServiceKindsByIdProvider.overrideWith(
          (ref) async => {for (final k in kinds) k.id: k},
        ),
        serviceKindsProvider.overrideWith((ref) async => kinds),
        serviceClockSnapshotProvider(apex.id).overrideWith(
          (ref) async => ServiceClockSnapshot(
            schedules: [sched('annual'), sched('ip')],
            records: const [],
            evaluate: (_, _) => [
              status(kinds[0], ServiceClockSeverity.overdue, DateTime(2026)),
              status(kinds[1], ServiceClockSeverity.ok, DateTime(2027, 5)),
            ],
          ),
        ),
      ],
    );

    expect(tester.takeException(), isNull);
    final clocks = tester.getRect(find.byType(ServiceClocksCard));
    expect(clocks.width, 320);
    expect(
      find.descendant(
        of: find.byType(ServiceClocksCard),
        matching: find.textContaining('Annual service'),
      ),
      findsWidgets,
    );
  });

  // Only Location and Notes switched on, and an item with no notes: the
  // Notes section builds nothing, so Location has the page to itself.
  testWidgets('a rail card is full width when no main card draws', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      locale: _en,
      size: _wide,
      settingsNotifier: settingsWith([
        for (final s in EquipmentDetailSectionConfig.defaultSections)
          s.copyWith(
            visible:
                s.id == EquipmentDetailSectionId.location ||
                s.id == EquipmentDetailSectionId.notes,
          ),
      ]),
    );

    final locationCard = tester.getRect(find.byType(EquipmentLocationCard));
    expect(locationCard.left, 16);
    expect(locationCard.width, 760);
  });

  // Flutter's own tab order goes by position on screen, which would take
  // the rail's first card before the rest of the main column.
  testWidgets('tabbing finishes the main column before it enters the rail', (
    tester,
  ) async {
    // Tall enough that nothing scrolls as focus moves.
    await pumpGearPage(tester, locale: _en, size: const Size(792, 6000));
    final railLeft = tester.getRect(find.byType(EquipmentLocationCard)).left;
    final columnsTop = cardOf(tester, details).top;

    // Tab until focus comes round again. The first press does not land on
    // the page's first control, so the round is read from its top: the bar.
    final round = <FocusNode>[];
    for (var i = 0; i < 120; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final node = FocusManager.instance.primaryFocus;
      if (node == null || round.contains(node)) break;
      round.add(node);
    }
    var start = 0;
    for (var i = 1; i < round.length; i++) {
      if (round[i].rect.top < round[start].rect.top) start = i;
    }
    final order = [
      for (final node in [...round.skip(start), ...round.take(start)])
        // The bar and the header are in neither column.
        if (node.rect.top >= columnsTop)
          node.rect.left >= railLeft ? 'rail' : 'main',
    ];

    expect(order, contains('main'));
    expect(order, contains('rail'));
    expect(order.first, 'main');
    expect(
      order.join(' '),
      isNot(contains('rail main')),
      reason: 'focus left the rail for the main column: $order',
    );
  });

  testWidgets('the rail is on the trailing side in a right-to-left locale', (
    tester,
  ) async {
    await pumpGearPage(tester, locale: const Locale('ar'), size: _wide);

    final detailsCard = cardOf(
      tester,
      AppLocalizationsAr().equipment_detail_detailsTitle,
    );
    final locationCard = tester.getRect(find.byType(EquipmentLocationCard));
    expect(locationCard.right, lessThan(detailsCard.left));
    expect(locationCard.left, 16);
  });
}
