import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_equipment_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_edit_cards.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_card_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_gear_geofence.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_set_use.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_gear_tree_view.dart';
import 'package:submersion/features/dive_log/presentation/widgets/geofence_suggestion_banner.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set_geofence.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/entities/set_bundle.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/set_bundle_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';

/// The Equipment card of the dive page, edited in place (issue #4527,
/// plan 5).
void main() {
  final l = AppLocalizationsEn();
  final t0 = DateTime.utc(2026, 3, 9);
  const wing = EquipmentItem(
    id: 'wing',
    name: 'Wing',
    type: EquipmentType.wing,
  );
  const fins = EquipmentItem(
    id: 'fins',
    name: 'Fins',
    type: EquipmentType.fins,
  );
  const mask = EquipmentItem(
    id: 'mask',
    name: 'Mask',
    type: EquipmentType.mask,
  );
  const reef = DiveSite(
    id: 'reef',
    name: 'Reef',
    location: GeoPoint(27.0, 34.0),
    altitude: 0,
  );
  final warm = EquipmentSet(
    id: 'warm',
    name: 'Warm water',
    equipmentIds: const ['wing'],
    items: const [wing],
    createdAt: t0,
    updatedAt: t0,
  );
  final dive = Dive(
    id: 'dive',
    dateTime: t0,
    gear: const [
      GearLink(item: fins),
      GearLink(item: mask, viaSetId: 'warm'),
    ],
  );

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<RecordEditController<Dive>> pump(
    WidgetTester tester,
    Dive d, {
    double width = 900,
    bool editor = true,
    bool routed = false,
  }) async {
    tester.view.physicalSize = Size(width, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = RecordEditController<Dive>(onSave: (_) async {})
      ..unlock(d);
    if (editor) controller.openCard('equipment');
    addTearDown(controller.dispose);
    final home = Scaffold(
      body: SingleChildScrollView(
        child: RecordEditScope<Dive>(
          controller: controller,
          child: editor
              ? DiveEquipmentCardEditor(session: controller.session!)
              : DiveEquipmentSection(dive: controller.session!.working),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          equipmentSetSelectionInputsProvider.overrideWith(
            (ref) async => EquipmentSetSelectionInputs(
              sets: [warm],
              geofences: [
                EquipmentSetGeofence(
                  id: 'g',
                  setId: 'warm',
                  latitude: 27,
                  longitude: 34,
                  radiusMeters: 5000,
                  createdAt: t0,
                  updatedAt: t0,
                ),
              ],
            ),
          ),
          setBundleProvider(
            'warm',
          ).overrideWith((ref) async => const SetBundle(setId: 'warm')),
        ],
        child: routed
            ? MaterialApp.router(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                routerConfig: GoRouter(
                  routes: [
                    GoRoute(path: '/', builder: (_, _) => home),
                    GoRoute(
                      path: '/equipment/:id',
                      builder: (_, state) =>
                          Text('item ${state.pathParameters['id']}'),
                    ),
                  ],
                ),
              )
            : MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: home,
              ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  /// Picks [reef] for the sitting, as the header's site row does.
  Future<void> pickReef(
    WidgetTester tester,
    RecordEditController<Dive> c,
  ) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    await tester.runAsync(() async {
      c.session!.set(diveSiteField, reef);
      reevaluateGearForSite(c.session!, read: container.read);
      await c.session!.settled();
    });
    await tester.pumpAndSettle();
  }

  testWidgets('opening and closing leaves the sitting clean', (tester) async {
    final c = await pump(tester, dive);
    c.closeCard('equipment');
    await tester.pumpAndSettle();
    expect(c.session!.isDirty, isFalse);
  });

  testWidgets('add from the picker, several at once', (tester) async {
    final c = await pump(tester, dive.copyWith(gear: const []));

    await tester.tap(find.text(l.diveLog_edit_add));
    await tester.pumpAndSettle();
    final sheet = tester.widget<EquipmentPickerSheet>(
      find.byType(EquipmentPickerSheet),
    );
    await tester.runAsync(() async {
      sheet.onEquipmentConfirmed!(const [fins, mask]);
      await c.session!.settled();
    });
    await tester.pumpAndSettle();

    expect(
      [for (final g in c.session!.working.gear) g.item.id],
      ['fins', 'mask'],
    );
    expect(c.session!.changedCardIds, {'equipment'});
  });

  testWidgets('gear not owned is added from the dive and outlives a cancel '
      '(issue #3326)', (tester) async {
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
    }

    final addRow = find.byKey(const ValueKey('equipment-picker-add-not-owned'));
    final c = await pump(tester, dive.copyWith(gear: const []));
    await tester.tap(find.text(l.diveLog_edit_add));
    await tester.pumpAndSettle();
    await settle();
    await tester.tap(addRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('not-owned-type')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Fins');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fins').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('not-owned-name')),
      'Avanti',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('not-owned-add')));
    await settle();
    await settle();

    final added = c.session!.valueOf(diveGearField).single.item;
    expect((added.name, added.status), ('Avanti', EquipmentStatus.rental));
    expect(find.byType(EquipmentPickerSheet), findsNothing);

    // The dive's edits go; the item is a record of its own, and stays.
    c.lock();
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, dive.copyWith(gear: const []));
    await tester.tap(find.text(l.diveLog_edit_add));
    await tester.pumpAndSettle();
    await settle();
    expect(
      find.descendant(
        of: find.byType(EquipmentPickerSheet),
        matching: find.text('Avanti'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a set removed asks keep or remove', (tester) async {
    final c = await pump(tester, dive);

    await tester.tap(find.byTooltip(l.diveLog_gear_removeSet).first);
    await tester.pumpAndSettle();
    expect(find.text(l.diveLog_gear_removeSetTitle), findsOneWidget);
    await tester.tap(find.text(l.diveLog_gear_removeSetKeepGear));
    await tester.pumpAndSettle();

    expect([for (final g in c.session!.working.gear) g.viaSetId], [null, null]);
  });

  testWidgets('a part removed through the gear tree keeps the rest', (
    tester,
  ) async {
    final c = await pump(tester, dive);

    tester
        .widget<DiveGearTreeView>(find.byType(DiveGearTreeView))
        .onRemovePart!('fins');
    await tester.pumpAndSettle();

    expect([for (final g in c.session!.working.gear) g.item.id], ['mask']);
    expect(c.session!.changedCardIds, {'equipment'});
  });

  group('Save as set leaves gear not owned out (issue #3326)', () {
    const rental = EquipmentItem(
      id: 'rental',
      name: 'Rented BCD',
      type: EquipmentType.bcd,
      status: EquipmentStatus.rental,
      isActive: false,
    );

    testWidgets('the set holds the rest', (tester) async {
      final equipment = EquipmentRepository();
      final own = (await tester.runAsync(
        () async => [
          await equipment.createEquipment(fins),
          await equipment.createEquipment(mask),
        ],
      ))!;
      await pump(
        tester,
        dive.copyWith(
          gear: [
            for (final item in [...own, rental]) GearLink(item: item),
          ],
        ),
      );
      await tester.tap(find.text(l.diveLog_edit_saveAsSet));
      await tester.pumpAndSettle();
      expect(find.text(l.diveLog_edit_saveAsSetDialog_content(2)), findsOne);
      expect(find.text("1 item you don't own is left out."), findsOne);

      await tester.enterText(
        find.widgetWithText(TextField, l.diveLog_edit_saveAsSetDialog_setName),
        'Reef kit',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      final sets = (await tester.runAsync(
        EquipmentSetRepository().getAllSets,
      ))!;
      expect(sets.single.equipmentIds, unorderedEquals(own.map((e) => e.id)));
    });

    testWidgets('but not an item kept with their gear since it was picked', (
      tester,
    ) async {
      final equipment = EquipmentRepository();
      final stored = (await tester.runAsync(
        () => equipment.createEquipment(rental),
      ))!;
      // The dive holds the item as it was when it was picked.
      await pump(tester, dive.copyWith(gear: [GearLink(item: stored)]));
      TextButton button() => tester.widget<TextButton>(
        find.ancestor(
          of: find.text(l.diveLog_edit_saveAsSet),
          matching: find.bySubtype<TextButton>(),
        ),
      );
      expect(button().onPressed, isNull);

      // Keep with my gear turned on, on the item's own page.
      await tester.runAsync(() async {
        await equipment.updateEquipment(stored.copyWith(isActive: true));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      expect(button().onPressed, isNotNull);

      await tester.tap(find.text(l.diveLog_edit_saveAsSet));
      await tester.pumpAndSettle();
      expect(find.text(l.diveLog_edit_saveAsSetDialog_content(1)), findsOne);
      expect(find.text("1 item you don't own is left out."), findsNothing);
    });

    testWidgets('with nothing else on the dive it is off', (tester) async {
      await pump(tester, dive.copyWith(gear: const [GearLink(item: rental)]));
      expect(
        tester
            .widget<TextButton>(
              find.ancestor(
                of: find.text(l.diveLog_edit_saveAsSet),
                matching: find.bySubtype<TextButton>(),
              ),
            )
            .onPressed,
        isNull,
      );
    });
  });

  testWidgets('a set used leaves out a member not owned since (#3326)', (
    tester,
  ) async {
    // No diver is known here, so nothing but the status can keep it off.
    final c = await pump(tester, dive);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    unawaited(
      useSetInSitting(
        c.session!,
        warm,
        [
          wing,
          fins.copyWith(
            id: 'returned',
            status: EquipmentStatus.rental,
            isActive: false,
          ),
        ],
        read: container.read,
        auto: true,
      ),
    );
    await tester.runAsync(() => c.session!.settled());
    await tester.pumpAndSettle();

    final ids = [for (final g in c.session!.working.gear) g.item.id];
    expect(ids, contains('wing'));
    expect(ids, isNot(contains('returned')));
  });

  testWidgets('Clear all empties the gear', (tester) async {
    final c = await pump(tester, dive);

    await tester.tap(find.text(l.diveLog_edit_clearAllEquipment));
    await tester.pumpAndSettle();

    expect(c.session!.working.gear, isEmpty);
    expect(find.text(l.diveLog_edit_noEquipmentSelected), findsOneWidget);
  });

  testWidgets('the suggestion applied fills the gear; dismissed, it goes', (
    tester,
  ) async {
    final c = await pump(tester, dive);
    await pickReef(tester, c);
    expect(find.byType(GeofenceSuggestionBanner), findsOneWidget);

    await tester.tap(find.text(l.diveLog_edit_geofenceSuggestion_apply));
    await tester.runAsync(() => c.session!.settled());
    await tester.pumpAndSettle();

    expect([
      for (final g in c.session!.working.gear) g.item.id,
    ], contains('wing'));
    expect(find.byType(GeofenceSuggestionBanner), findsNothing);
  });

  testWidgets('a dismissed suggestion goes', (tester) async {
    final c = await pump(tester, dive);
    await pickReef(tester, c);

    await tester.tap(find.text(l.common_action_dismiss));
    await tester.pumpAndSettle();

    expect(find.byType(GeofenceSuggestionBanner), findsNothing);
    expect(geofenceSuggestion(c.session!), isNull);
  });

  testWidgets('in the open card the suggestion waits while another card is '
      'open: it must not push that one down', (tester) async {
    final c = await pump(tester, dive);
    c.openCard('header');
    await pickReef(tester, c);
    expect(find.byType(GeofenceSuggestionBanner), findsNothing);

    c.closeCard('header');
    await tester.pumpAndSettle();
    expect(find.byType(GeofenceSuggestionBanner), findsOneWidget);
  });

  testWidgets('the closed card shows the suggestion only once the editors '
      'close', (tester) async {
    final c = await pump(tester, dive, editor: false);
    c.openCard('header');
    await pickReef(tester, c);
    expect(find.byType(GeofenceSuggestionBanner), findsNothing);

    c.closeCard('header');
    await tester.pumpAndSettle();
    expect(find.byType(GeofenceSuggestionBanner), findsOneWidget);
  });

  testWidgets('locked, the closed card shows no suggestion', (tester) async {
    final c = await pump(tester, dive, editor: false);
    await pickReef(tester, c);
    c.lock();
    await tester.pumpAndSettle();
    expect(find.byType(GeofenceSuggestionBanner), findsNothing);
  });

  // Exposure protection is a condition of the dive, kept on the
  // Environment card (issue #5144), so the Equipment card neither edits nor
  // shows it.
  testWidgets('the editor has no exposure protection picker', (tester) async {
    await pump(tester, dive);
    expect(find.text(l.diveLog_edit_label_exposureProtection), findsNothing);
    expect(find.text(l.diveLog_edit_exposureProtectionCaption), findsNothing);
  });

  testWidgets('the closed card shows no recorded exposure protection', (
    tester,
  ) async {
    await pump(
      tester,
      dive.copyWith(exposureProtection: ExposureProtection.drysuit),
      editor: false,
    );
    expect(find.text(l.diveLog_detail_label_exposureProtection), findsNothing);
    expect(find.text(l.enum_exposureProtection_drysuit), findsNothing);
  });

  testWidgets('a recorded protection does not fill an empty card', (
    tester,
  ) async {
    final card = diveEditCards[DiveDetailSectionId.equipment]!;
    final bare = dive.copyWith(gear: const []);
    expect(
      card.isEmpty(bare.copyWith(exposureProtection: ExposureProtection.none)),
      isTrue,
    );
  });

  testWidgets('a gear row on the closed card opens its item', (tester) async {
    await pump(tester, dive, editor: false, routed: true);
    await tester.tap(find.text('Fins').last);
    await tester.pumpAndSettle();
    expect(find.text('item fins'), findsOneWidget);
  });

  testWidgets('the header actions fit at 360 px', (tester) async {
    await pump(tester, dive, width: 360);
    expect(tester.takeException(), isNull);
  });
}
