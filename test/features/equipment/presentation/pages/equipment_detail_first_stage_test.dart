import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_block.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_notice.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// A regulator set's page shows its first stage's values, and offers to
/// move its own to it (issue #5807).
void main() {
  final l = AppLocalizationsEn();
  const full = <String, Object>{
    'connection': 'din',
    'din_thread': 'm26x2',
    'cold_water_rated': 1,
    'environmentally_sealed': 0,
    'lp_ports': 4,
    'hp_ports': 2,
  };
  final dst = gearWith(
    'dst',
    EquipmentType.firstStage,
    name: 'DST left',
    attrs: full,
  );
  final mk25 = gearWith(
    'mk25',
    EquipmentType.firstStage,
    name: 'MK25 right',
    attrs: {'connection': 'yoke'},
  );
  final empty = gearWith('empty', EquipmentType.firstStage, name: 'Old DS4');
  EquipmentItem set([Map<String, Object> attrs = const {}]) =>
      gearWith('g1', EquipmentType.regulator, name: 'Stage reg', attrs: attrs);

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final live = StateProvider.family<EquipmentItem?, String>((ref, id) => null);

  Future<GearPageHarness> pump(
    WidgetTester tester,
    EquipmentItem item,
    List<EquipmentItem> parts, {
    Size size = const Size(600, 2400),
    bool openUnlocked = false,
    Map<String, EquipmentItem> storedNow = const {},
  }) async {
    await tester.runAsync(() => storeAssembly(item, parts));
    return pumpGearPage(
      tester,
      item: item,
      size: size,
      openUnlocked: openUnlocked,
      locale: const Locale('en'),
      components: partsOf('g1', parts),
      extraOverrides: [
        for (final part in parts)
          equipmentItemProvider(part.id).overrideWith(
            (ref) async =>
                ref.watch(live(part.id)) ?? storedNow[part.id] ?? part,
          ),
      ],
    );
  }

  Finder inBlock(String stageId, String text) => find.descendant(
    of: find.byKey(ValueKey('first-stage-block-$stageId')),
    matching: find.text(text),
  );
  final move = find.byKey(const ValueKey('first-stage-move'));
  final confirm = find.byKey(const ValueKey('first-stage-move-confirm'));

  bool unlocked(WidgetTester tester) =>
      find.byType(GearItemDetailsEditor).evaluate().isNotEmpty;

  group('the locked page', () {
    testWidgets('shows the stage\'s values, not the set\'s own', (
      tester,
    ) async {
      await pump(tester, set({'lp_ports': 5, 'dry_weight_kg': 1.5}), [dst]);

      expect(
        find.text(l.equipment_firstStage_from('DST left')),
        findsOneWidget,
      );
      expect(inBlock('dst', 'DIN'), findsOneWidget);
      expect(inBlock('dst', '4'), findsOneWidget);
      expect(inBlock('dst', '2'), findsOneWidget);
      expect(find.text('5'), findsNothing);
      // What is the set's own stays outside the block.
      expect(find.textContaining('1.5'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(FirstStageSpecsBlock),
          matching: find.textContaining('1.5'),
        ),
        findsNothing,
      );
    });

    testWidgets('has a block for each first stage, in part order', (
      tester,
    ) async {
      await pump(tester, set(), [mk25, dst]);

      final blocks = tester
          .widgetList<FirstStageSpecsBlock>(find.byType(FirstStageSpecsBlock))
          .map((b) => b.stage.id);
      expect(blocks, ['mk25', 'dst']);
    });

    testWidgets('lines up the values of every block', (tester) async {
      await pump(tester, set(), [mk25, dst]);

      // The second has longer labels than the first.
      expect(
        tester.getTopLeft(inBlock('mk25', 'Yoke (INT)')).dx,
        tester.getTopLeft(inBlock('dst', 'DIN')).dx,
      );
    });

    testWidgets('says when the first stage has no values', (tester) async {
      await pump(tester, set(), [empty]);

      expect(inBlock('empty', l.equipment_firstStage_empty), findsOneWidget);
      expect(find.byType(FirstStageSpecsNotice), findsNothing);
    });

    testWidgets('shows a regulator with no first stage its own values', (
      tester,
    ) async {
      final second = gearWith('xtx', EquipmentType.secondStage);
      await pump(tester, set({'lp_ports': 5}), [second]);

      expect(find.text('5'), findsOneWidget);
      expect(find.byType(FirstStageSpecsBlock), findsNothing);
      expect(find.byType(FirstStageSpecsNotice), findsNothing);
    });

    testWidgets('lists the set\'s own values in the notice', (tester) async {
      await pump(tester, set({'lp_ports': 5, 'hp_ports': 3}), [dst]);

      expect(
        find.text(
          l.equipment_firstStage_ownDetails('LP ports: 5 · HP ports: 3'),
        ),
        findsOneWidget,
      );
      expect(move, findsOneWidget);
    });

    testWidgets('offers no move in a view-only browser (issue #4165)', (
      tester,
    ) async {
      ViewOnlyMode.instance.debugActive = true;
      addTearDown(applyGlobalTestDefaults);
      await pump(tester, set({'lp_ports': 5}), [dst]);

      expect(
        find.text(l.equipment_firstStage_ownDetails('LP ports: 5')),
        findsOneWidget,
      );
      expect(move, findsNothing);
    });
  });

  testWidgets('the heading opens the first stage\'s page', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (_, ref, _) => FirstStageSpecsBlock(
                stage: dst,
                units: ref.watch(unitFormatterProvider),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/equipment/:id',
          builder: (_, state) => Text('ITEM ${state.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: (await getBaseOverrides()).cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.equipment_firstStage_from('DST left')));
    await tester.pumpAndSettle();

    expect(find.text('ITEM dst'), findsOneWidget);
  });

  testWidgets('a stage edited on its own page shows its new values here', (
    tester,
  ) async {
    await pump(tester, set(), [dst], openUnlocked: true);
    ProviderScope.containerOf(
      tester.element(find.byType(FirstStageSpecsBlock)),
    ).read(live('dst').notifier).state = gearWith(
      'dst',
      EquipmentType.firstStage,
      name: 'DST left',
      attrs: {'lp_ports': 3},
    );
    await tester.pumpAndSettle();

    expect(inBlock('dst', '3'), findsOneWidget);
    expect(inBlock('dst', 'DIN'), findsNothing);
  });

  group('Move', () {
    testWidgets('asks nothing when no value differs, and starts editing', (
      tester,
    ) async {
      final harness = await pump(
        tester,
        set({'connection': 'din', 'lp_ports': 5}),
        [empty],
      );
      expect(unlocked(tester), isFalse);
      await tester.tap(move);
      await tester.pumpAndSettle();

      expect(confirm, findsNothing);
      expect(unlocked(tester), isTrue);
      expect(find.byType(FirstStageSpecsNotice), findsNothing);
      expect(inBlock('empty', '5'), findsOneWidget);
      expect(harness.save.calls, isEmpty);
    });

    testWidgets('starts on the stage\'s value where the two differ', (
      tester,
    ) async {
      await pump(tester, set({'lp_ports': 5, 'hp_ports': 2}), [dst]);
      await tester.tap(move);
      await tester.pumpAndSettle();

      expect(unlocked(tester), isFalse);
      expect(find.text(l.equipment_firstStage_onSet('5')), findsOneWidget);
      expect(find.text(l.equipment_firstStage_onStage('4')), findsOneWidget);
      // Equal values are nothing to choose between.
      expect(find.text(l.equipment_firstStage_onSet('2')), findsNothing);
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(inBlock('dst', '4'), findsOneWidget);
    });

    testWidgets('takes the set\'s value once chosen', (tester) async {
      await pump(tester, set({'lp_ports': 5}), [dst]);
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.equipment_firstStage_onSet('5')));
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(inBlock('dst', '5'), findsOneWidget);
    });

    testWidgets('asks which of several stages, and moves to the ticked ones '
        'only', (tester) async {
      await pump(tester, set({'hp_ports': 3}), [empty, mk25]);
      await tester.tap(move);
      await tester.pumpAndSettle();

      expect(find.text(l.equipment_firstStage_whichStages), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('first-stage-tick-mk25')));
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(inBlock('empty', '3'), findsOneWidget);
      expect(inBlock('mk25', '3'), findsNothing);
    });

    testWidgets('moves to a stage unticked and then ticked again', (
      tester,
    ) async {
      await pump(tester, set({'hp_ports': 3}), [empty, mk25]);
      await tester.tap(move);
      await tester.pumpAndSettle();
      for (var tap = 0; tap < 2; tap++) {
        await tester.tap(find.byKey(const ValueKey('first-stage-tick-mk25')));
        await tester.pumpAndSettle();
      }
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(inBlock('empty', '3'), findsOneWidget);
      expect(inBlock('mk25', '3'), findsOneWidget);
    });

    testWidgets('needs at least one stage ticked', (tester) async {
      await pump(tester, set({'hp_ports': 3}), [empty, mk25]);
      await tester.tap(move);
      await tester.pumpAndSettle();
      for (final id in ['empty', 'mk25']) {
        await tester.tap(find.byKey(ValueKey('first-stage-tick-$id')));
      }
      await tester.pumpAndSettle();

      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    });

    testWidgets('dismissed, leaves the page locked and the notice up', (
      tester,
    ) async {
      await pump(tester, set({'lp_ports': 5}), [dst]);
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.common_action_cancel));
      await tester.pumpAndSettle();

      expect(unlocked(tester), isFalse);
      expect(find.byType(FirstStageSpecsNotice), findsOneWidget);
    });

    testWidgets('saves the change under Details', (tester) async {
      final harness = await pump(tester, set({'lp_ports': 5}), [empty]);
      harness.save.runHeld = false;
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.forms_save));
      await tester.pumpAndSettle();

      final call = harness.save.calls.single;
      expect(call.cards, {GearItemCardId.details.name});
      expect(curatedValues(call.after), isEmpty);
    });

    testWidgets('leaves the moved values on the page once saved', (
      tester,
    ) async {
      // What the stage's provider reads from now on. Nothing tells it to
      // read again: the save has to, before the sitting's own copy goes.
      final storedNow = <String, EquipmentItem>{};
      final harness = await pump(tester, set({'lp_ports': 5}), [
        empty,
      ], storedNow: storedNow);
      harness.save.runHeld = false;
      await tester.tap(move);
      await tester.pumpAndSettle();
      storedNow['empty'] = gearWith(
        'empty',
        EquipmentType.firstStage,
        name: 'Old DS4',
        attrs: {'lp_ports': 5},
      );
      await tester.tap(find.text(l.forms_save));
      await tester.pumpAndSettle();

      expect(unlocked(tester), isFalse);
      expect(inBlock('empty', '5'), findsOneWidget);
    });

    testWidgets('cancelled, brings the notice back', (tester) async {
      await pump(tester, set({'lp_ports': 5}), [empty]);
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.common_action_cancel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.forms_discard_discard));
      await tester.pumpAndSettle();

      expect(unlocked(tester), isFalse);
      expect(find.byType(FirstStageSpecsNotice), findsOneWidget);
      expect(inBlock('empty', '5'), findsNothing);
    });
  });

  for (final width in [360.0, 1200.0]) {
    testWidgets('long names and every value fit at $width wide', (
      tester,
    ) async {
      final long = gearWith(
        'dst',
        EquipmentType.firstStage,
        name: 'Apeks DST environmentally sealed first stage, left post, spare',
        attrs: full,
      );
      final other = gearWith(
        'mk25',
        EquipmentType.firstStage,
        name: 'Scubapro MK25 EVO T Black Tech first stage, right post, main',
        attrs: {...full, 'lp_ports': 5, 'connection': 'yoke'},
      );
      await pump(tester, set({...full, 'lp_ports': 7, 'hp_ports': 1}), [
        long,
        other,
      ], size: Size(width, 3000));
      expect(tester.takeException(), isNull);
      await tester.tap(move);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
