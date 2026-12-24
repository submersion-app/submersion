import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_gear_tree_view.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/features/equipment/figure/presentation/figure_number_badge.dart';
import 'package:submersion/features/equipment/presentation/providers/assembly_snapshot_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_group_header.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The shared gear renderer (issue #1487): the dive's sets as chips above
/// one list of top-level rows arranged by the diver's preference, set gear
/// and hand-added gear together (#2031), assemblies collapsed with their
/// parts underneath.
void main() {
  EquipmentItem item(String id, String name, EquipmentType type) =>
      EquipmentItem(id: id, name: name, type: type);
  final items = [
    item('mask', 'Cressi mask', EquipmentType.mask),
    item('reg', 'Cold water reg', EquipmentType.regulator),
    item('hose', 'Long hose', EquipmentType.hose),
    item('fins', 'Jets', EquipmentType.fins),
  ];
  const provenance = [
    GearProvenance(equipmentId: 'reg', viaSetId: 'winter'),
    GearProvenance(
      equipmentId: 'hose',
      viaEquipmentId: 'reg',
      viaSetId: 'winter',
    ),
    GearProvenance(equipmentId: 'fins', viaSetId: 'winter'),
  ];
  final links = gearLinksFor(items, provenance);
  final winter = EquipmentSet(
    id: 'winter',
    name: 'Winter kit',
    equipmentIds: const ['reg', 'fins'],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  final flat = EquipmentArrangement.defaults.copyWith(groupByType: false);
  // The template has grown since the dive was logged: the reg now also
  // lists a first stage, which this dive never received (issue #1988).
  EquipmentComponent edge(String parent, String child, int order) =>
      EquipmentComponent(
        id: '$parent-$child',
        parentEquipmentId: parent,
        componentEquipmentId: child,
        sortOrder: order,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
  final grownTemplate = ComponentsIndex.fromRows([
    edge('reg', 'hose', 0),
    edge('reg', 'first', 1),
  ]);

  Widget build({
    required EquipmentArrangement arrangement,
    List<GearLink>? gear,
    void Function(String)? onRemovePart,
    void Function(String)? onRemoveSubtree,
    void Function(String)? onRemoveSet,
    Widget Function(EquipmentItem)? rowTrailing,
    void Function(GearLink)? onUpdateAssembly,
    ComponentsIndex template = ComponentsIndex.empty,
    Set<String> activeParts = const {},
    List<EquipmentSet>? sets,
    String? selectedItemId,
    List<Diver> divers = const [],
    String? ownerReferenceDiverId,
    String? Function(String equipmentId)? overlapNote,
    void Function(EquipmentItem)? onTap,
    Locale locale = const Locale('en'),
    bool showServiceStatus = false,
    double? textScale,
  }) => ProviderScope(
    overrides: [
      allDiversProvider.overrideWith((ref) async => divers),
      equipmentArrangementProvider.overrideWithValue(arrangement),
      equipmentSetsProvider.overrideWith((ref) async => sets ?? [winter]),
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      equipmentComponentsIndexProvider.overrideWith((ref) async => template),
      activeComponentIdsProvider.overrideWith((ref) async => activeParts),
      equipmentRollupClockProvider.overrideWith((ref) async => const {}),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: textScale == null ? null : TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: DiveGearTreeView(
            links: gear ?? links,
            onTap: onTap,
            showServiceStatus: showServiceStatus,
            onRemovePart: onRemovePart,
            onRemoveSubtree: onRemoveSubtree,
            onRemoveSet: onRemoveSet,
            rowTrailing: rowTrailing,
            onUpdateAssembly: onUpdateAssembly,
            selectedItemId: selectedItemId,
            ownerReferenceDiverId: ownerReferenceDiverId,
            overlapNote: overlapNote,
          ),
        ),
      ),
    ),
  );

  // The dive figure names every item itself, so the rows carry no number
  // (issue #2774).
  testWidgets('rows never lead with a figure number badge', (tester) async {
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    expect(find.byType(FigureNumberBadge), findsNothing);
  });

  testWidgets('the item selected on the figure highlights its row', (
    tester,
  ) async {
    await tester.pumpWidget(build(arrangement: flat, selectedItemId: 'fins'));
    await tester.pumpAndSettle();
    ListTile row(String id) =>
        tester.widget<ListTile>(find.byKey(ValueKey('gear-row-$id')));
    expect(row('fins').tileColor, isNotNull);
    expect(row('mask').tileColor, isNull);
    expect(row('reg').tileColor, isNull);
  });

  group('owner chip (issue #2046)', () {
    final t = DateTime(2026);
    final divers = [
      Diver(id: 'owner', name: 'Bill', createdAt: t, updatedAt: t),
      Diver(id: 'wife', name: 'Anna', createdAt: t, updatedAt: t),
    ];
    final ownersReg = gearLinksFor(const [
      EquipmentItem(
        id: 'reg',
        diverId: 'owner',
        name: 'Reg',
        type: EquipmentType.regulator,
      ),
    ], const []);

    // A dense row carries the owner as the compact icon (issue #5542),
    // naming them in its tooltip, so the badge costs the name no width
    // (issue #5859).
    testWidgets('gear another profile owns shows its owner', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          gear: ownersReg,
          divers: divers,
          ownerReferenceDiverId: 'wife',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('equipment-owner-icon-owner')),
        findsOneWidget,
      );
      expect(find.byTooltip('Bill'), findsOneWidget);
    });

    testWidgets('the owner icon counts toward the room a name keeps', (
      tester,
    ) async {
      // 332 wide leaves this row's name just enough room beside the type
      // column, until the owner's icon takes its share.
      tester.view.physicalSize = const Size(332, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<Rect> labelOver(String reference) async {
        await tester.pumpWidget(
          build(
            arrangement: EquipmentArrangement.defaults,
            gear: ownersReg,
            divers: divers,
            ownerReferenceDiverId: reference,
            onTap: (_) {},
            rowTrailing: (_) => const SizedBox.square(dimension: 48),
          ),
        );
        await tester.pumpAndSettle();
        return tester.getRect(
          find.byKey(const ValueKey('equipment-group-header-regulator')),
        );
      }

      final tile = find.byKey(const ValueKey('gear-row-reg'));
      final own = await labelOver('owner');
      expect(own.right, lessThanOrEqualTo(tester.getRect(tile).left));
      final shared = await labelOver('wife');
      expect(shared.bottom, lessThanOrEqualTo(tester.getRect(tile).top));
    });

    testWidgets('the dive diver own gear shows no chip', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          gear: ownersReg,
          divers: divers,
          ownerReferenceDiverId: 'owner',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('equipment-owner-icon-owner')),
        findsNothing,
      );
    });
  });

  testWidgets('set chip above the list, assembly collapsed', (tester) async {
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Chip, 'Winter kit'), findsOneWidget);
    expect(find.text('Cold water reg'), findsOneWidget);
    expect(find.textContaining('1 component'), findsOneWidget);
    expect(find.text('Long hose'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Winter kit')).dy,
      lessThan(tester.getTopLeft(find.text('Cold water reg')).dy),
    );
  });

  testWidgets('hand-added gear sorts among the set\'s gear, not after it', (
    tester,
  ) async {
    // Issue #2031: a diver applies a set, swaps one item for another by
    // hand, and the swapped-in item trailed the set's gear whatever the
    // sort. Alphabetical type order puts the loose mask between the set's
    // fins and reg; the old per-set runs put it after both.
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Jets'), lessThan(top('Cressi mask')));
    expect(top('Cressi mask'), lessThan(top('Cold water reg')));
  });

  testWidgets('a dive with no set shows no set chips', (tester) async {
    await tester.pumpWidget(
      build(arrangement: flat, gear: looseGear([items.first])),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Chip), findsNothing);
    expect(find.text('Cressi mask'), findsOneWidget);
  });

  testWidgets('a set missing from the catalog still gets a chip', (
    tester,
  ) async {
    await tester.pumpWidget(
      build(
        arrangement: flat,
        gear: gearLinksFor(
          [items.first],
          const [GearProvenance(equipmentId: 'mask', viaSetId: 'deleted')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Chip, 'Set'), findsOneWidget);
  });

  testWidgets('a set with a blank name gets the fallback label', (
    tester,
  ) async {
    // The set editor accepts a name of spaces and trims it on save, so a
    // stored name can be empty; the chip must not render with no label.
    await tester.pumpWidget(
      build(
        arrangement: flat,
        sets: [winter.copyWith(name: '')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Chip, 'Set'), findsOneWidget);
  });

  testWidgets('expanding shows the parts indented under the assembly', (
    tester,
  ) async {
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show parts'));
    await tester.pumpAndSettle();
    expect(find.text('Long hose'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Long hose')).dx,
      greaterThan(tester.getTopLeft(find.text('Cold water reg')).dx),
    );
    expect(find.byTooltip('Hide parts'), findsOneWidget);
  });

  testWidgets('the row slot reaches every row, parts included', (tester) async {
    // The detail page puts the check-in chip here, and a part (a cell, a
    // hose) takes check-ins like any other item.
    await tester.pumpWidget(
      build(arrangement: flat, rowTrailing: (item) => Text('slot-${item.id}')),
    );
    await tester.pumpAndSettle();
    for (final id in ['mask', 'reg', 'fins']) {
      expect(find.text('slot-$id'), findsOneWidget, reason: id);
    }
    expect(find.text('slot-hose'), findsNothing);
    await tester.tap(find.byTooltip('Show parts'));
    await tester.pumpAndSettle();
    expect(find.text('slot-hose'), findsOneWidget);
  });

  testWidgets('the arrangement groups every top-level row by type', (
    tester,
  ) async {
    await tester.pumpWidget(build(arrangement: EquipmentArrangement.defaults));
    await tester.pumpAndSettle();
    // One header per type across the whole dive, set and loose gear alike,
    // so the loose mask lands between the set's fins and reg (#2031). The
    // hose is a part and gets no header.
    final headers = tester
        .widgetList<EquipmentGroupHeader>(find.byType(EquipmentGroupHeader))
        .map((h) => h.type)
        .toList();
    expect(headers, [
      EquipmentType.fins,
      EquipmentType.mask,
      EquipmentType.regulator,
    ]);
  });

  testWidgets('edit mode offers the three removals', (tester) async {
    String? part, subtree, set;
    await tester.pumpWidget(
      build(
        arrangement: flat,
        onRemovePart: (id) => part = id,
        onRemoveSubtree: (id) => subtree = id,
        onRemoveSet: (id) => set = id,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove set from this dive'));
    expect(set, 'winter');
    await tester.tap(find.byTooltip('Remove assembly and its parts'));
    expect(subtree, 'reg');
    await tester.tap(find.byTooltip('Show parts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove part'));
    expect(part, 'hose');
    // A loose top-level row is a one-row subtree and keeps the edit page's
    // existing tooltip.
    expect(find.byTooltip('Remove equipment'), findsNWidgets(2));
  });

  testWidgets('read mode shows no remove affordances', (tester) async {
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('a set-only callback shows no row controls that would do '
      'nothing', (tester) async {
    await tester.pumpWidget(build(arrangement: flat, onRemoveSet: (_) {}));
    await tester.pumpAndSettle();
    // Only the set chip's own delete button; no per-row close icons.
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byTooltip('Remove set from this dive'), findsOneWidget);
    expect(find.byTooltip('Remove assembly and its parts'), findsNothing);
    expect(find.byTooltip('Remove equipment'), findsNothing);
  });

  testWidgets('each row shows a control only for the callback it would call', (
    tester,
  ) async {
    await tester.pumpWidget(build(arrangement: flat, onRemoveSubtree: (_) {}));
    await tester.pumpAndSettle();
    // Top-level rows remove through onRemoveSubtree, so they get a control.
    expect(find.byTooltip('Remove assembly and its parts'), findsOneWidget);
    expect(find.byTooltip('Remove equipment'), findsNWidgets(2));
    // A part removes through onRemovePart, which was not provided, so it
    // gets no control rather than a dead one.
    await tester.tap(find.byTooltip('Show parts'));
    await tester.pumpAndSettle();
    expect(find.text('Long hose'), findsOneWidget);
    expect(find.byTooltip('Remove part'), findsNothing);
  });

  testWidgets('an assembly behind its template says how many of its parts '
      'the dive carries', (tester) async {
    await tester.pumpWidget(
      build(
        arrangement: flat,
        template: grownTemplate,
        activeParts: const {'hose', 'first'},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 components'), findsOneWidget);
    expect(find.textContaining('1 component'), findsNothing);
  });

  testWidgets('a retired template part is not missing, so the count stays '
      'plain', (tester) async {
    await tester.pumpWidget(
      build(
        arrangement: flat,
        template: grownTemplate,
        activeParts: const {'hose'},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 component'), findsOneWidget);
    expect(find.textContaining(' of '), findsNothing);
  });

  testWidgets('edit mode offers the update on a behind assembly and hands '
      'back its row', (tester) async {
    GearLink? updated;
    await tester.pumpWidget(
      build(
        arrangement: flat,
        template: grownTemplate,
        activeParts: const {'hose', 'first'},
        onUpdateAssembly: (link) => updated = link,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add missing parts'), findsOneWidget);
    await tester.tap(find.byTooltip('Add missing parts'));
    expect(updated?.item.id, 'reg');
    expect(updated?.viaSetId, 'winter');
  });

  testWidgets('read mode shows the count but no update control', (
    tester,
  ) async {
    await tester.pumpWidget(
      build(
        arrangement: flat,
        template: grownTemplate,
        activeParts: const {'hose', 'first'},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 components'), findsOneWidget);
    expect(find.byTooltip('Add missing parts'), findsNothing);
  });

  testWidgets('an assembly that is up to date offers no update', (
    tester,
  ) async {
    await tester.pumpWidget(
      build(
        arrangement: flat,
        template: ComponentsIndex.fromRows([edge('reg', 'hose', 0)]),
        activeParts: const {'hose'},
        onUpdateAssembly: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add missing parts'), findsNothing);
  });

  testWidgets('identical items on a dive are told apart', (tester) async {
    EquipmentItem pouch(String id, String mark) => EquipmentItem(
      id: id,
      name: 'Pouches',
      type: EquipmentType.other,
      brand: 'Palantic',
      model: 'Drop-Bottom',
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: id,
          key: EquipmentAttrKeys.identifier,
          valueText: mark,
        ),
      ],
    );
    await tester.pumpWidget(
      build(
        arrangement: flat,
        gear: gearLinksFor([pouch('b', 'P2'), pouch('a', 'P1')], const []),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Palantic Drop-Bottom · ID P1'), findsOneWidget);
    expect(find.text('Palantic Drop-Bottom · ID P2'), findsOneWidget);
  });

  group('shared gear note (issue #2853)', () {
    testWidgets('an item also on another profile dive says so', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          overlapNote: (id) =>
              id == 'mask' ? "Also on Anna's dive, 10:02" : null,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Also on Anna's dive, 10:02"), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
    });

    testWidgets('no note without the callback', (tester) async {
      await tester.pumpWidget(build(arrangement: flat));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.info_outline), findsNothing);
    });
  });

  // A grouped list names each type in a column at the left, beside the
  // type's first row, rather than on a heading row of its own: most types
  // on a dive hold one item, so a heading row nearly doubled the card's
  // height (issue #5859).
  group('type gutter (issue #5859)', () {
    final rig = gearLinksFor(
      [
        item('mask', 'Cressi mask', EquipmentType.mask),
        item('teric1', 'Teric black', EquipmentType.computer),
        item('teric2', 'Teric bronze', EquipmentType.computer),
        item('reg', 'Cold water reg', EquipmentType.regulator),
        item('hose', 'Long hose', EquipmentType.hose),
      ],
      const [GearProvenance(equipmentId: 'hose', viaEquipmentId: 'reg')],
    );
    const grouped = EquipmentArrangement.defaults;
    Finder header(EquipmentType type) =>
        find.byKey(ValueKey('equipment-group-header-${type.name}'));
    Finder row(String id) => find.byKey(ValueKey('gear-row-$id'));

    testWidgets('a type label sits beside its first row, not above it', (
      tester,
    ) async {
      await tester.pumpWidget(build(arrangement: grouped, gear: rig));
      await tester.pumpAndSettle();
      for (final (type, id) in [
        (EquipmentType.mask, 'mask'),
        (EquipmentType.computer, 'teric1'),
        (EquipmentType.regulator, 'reg'),
      ]) {
        final label = tester.getRect(header(type));
        final tile = tester.getRect(row(id));
        expect(label.right, lessThanOrEqualTo(tile.left), reason: id);
        expect(label.center.dy, closeTo(tile.center.dy, 1), reason: id);
      }
    });

    testWidgets('every top-level row starts at the same column', (
      tester,
    ) async {
      await tester.pumpWidget(build(arrangement: grouped, gear: rig));
      await tester.pumpAndSettle();
      final lefts = {
        for (final id in ['mask', 'teric1', 'teric2', 'reg'])
          tester.getTopLeft(row(id)).dx,
      };
      expect(lefts, hasLength(1));
      // The second computer shares its type's label: no label of its own.
      expect(header(EquipmentType.computer), findsOneWidget);
    });

    testWidgets('no row is spent on a heading', (tester) async {
      await tester.pumpWidget(build(arrangement: grouped, gear: rig));
      await tester.pumpAndSettle();
      final groupedHeight = tester
          .getSize(find.byType(DiveGearTreeView))
          .height;
      await tester.pumpWidget(build(arrangement: flat, gear: rig));
      await tester.pumpAndSettle();
      final flatHeight = tester.getSize(find.byType(DiveGearTreeView)).height;
      expect(groupedHeight, closeTo(flatHeight, 1));
    });

    testWidgets('parts indent past the gutter, under their assembly', (
      tester,
    ) async {
      await tester.pumpWidget(build(arrangement: grouped, gear: rig));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show parts'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(row('hose')).dx,
        greaterThan(tester.getTopLeft(row('reg')).dx),
      );
    });

    testWidgets('a flat list has no gutter', (tester) async {
      await tester.pumpWidget(build(arrangement: flat, gear: rig));
      await tester.pumpAndSettle();
      final treeLeft = tester.getTopLeft(find.byType(DiveGearTreeView)).dx;
      expect(tester.getTopLeft(row('mask')).dx, treeLeft);
      expect(find.byType(EquipmentGroupHeader), findsNothing);
    });

    // How many lines [text]'s characters from [from] to [to] fall on, in
    // the paragraph that renders [text].
    int linesSpanned(WidgetTester tester, String text, int from, int to) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
      return paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: from, extentOffset: to),
          )
          .map((box) => box.top)
          .toSet()
          .length;
    }

    testWidgets('large text keeps every word of a type name whole', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: build(arrangement: grouped, gear: rig),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // "Computer" of "Dive Computer" stays on one line.
      expect(linesSpanned(tester, 'Dive Computer', 5, 13), 1);
    });

    testWidgets('on a phone a long type name wraps between its words', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        build(
          arrangement: grouped,
          gear: gearLinksFor([
            item('teric', 'Teric black', EquipmentType.computer),
          ], const []),
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.getRect(header(EquipmentType.computer));
      final tile = tester.getRect(row('teric'));
      // Still beside the row, wrapped onto two lines rather than widening
      // the column to the whole name, and never inside "Computer".
      expect(label.right, lessThanOrEqualTo(tile.left));
      expect(linesSpanned(tester, 'Dive Computer', 0, 13), 2);
      expect(linesSpanned(tester, 'Dive Computer', 5, 13), 1);
    });

    testWidgets('a Japanese type name wraps between characters, as CJK '
        'text may', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        build(
          arrangement: grouped,
          locale: const Locale('ja'),
          gear: gearLinksFor([
            item('teric', 'Teric black', EquipmentType.computer),
          ], const []),
        ),
      );
      await tester.pumpAndSettle();
      // The whole name is no single unbreakable word: the column keeps to
      // its cap rather than growing to the name's full width.
      expect(
        tester.getSize(header(EquipmentType.computer)).width,
        lessThanOrEqualTo(360 * DiveGearTreeView.maxGutterScreenShare),
      );
    });

    testWidgets('the service dot counts toward the room a name keeps', (
      tester,
    ) async {
      // 328 wide leaves the regulator's name just enough room beside the
      // type column, until a present-tense view reserves the dot's place.
      tester.view.physicalSize = const Size(328, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<Rect> labelWith({required bool serviceStatus}) async {
        await tester.pumpWidget(
          build(
            arrangement: grouped,
            gear: gearLinksFor([
              item('reg', 'Cold water reg', EquipmentType.regulator),
            ], const []),
            onTap: (_) {},
            rowTrailing: (_) => const SizedBox.square(dimension: 48),
            showServiceStatus: serviceStatus,
          ),
        );
        await tester.pumpAndSettle();
        return tester.getRect(header(EquipmentType.regulator));
      }

      final past = await labelWith(serviceStatus: false);
      expect(past.right, lessThanOrEqualTo(tester.getRect(row('reg')).left));
      final present = await labelWith(serviceStatus: true);
      expect(present.bottom, lessThanOrEqualTo(tester.getRect(row('reg')).top));
    });

    testWidgets('wherever the column shows, every name keeps its room', (
      tester,
    ) async {
      // The invariant behind the fallback, checked across phone widths:
      // the width ListTile hands a row's title, after its icon and its
      // trailing controls with their gap, never drops below minNameWidth.
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      final one = gearLinksFor([
        item('reg', 'Cold water reg', EquipmentType.regulator),
      ], const []);
      for (var width = 300.0; width <= 420; width += 2) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          build(
            arrangement: grouped,
            gear: one,
            onTap: (_) {},
            rowTrailing: (_) => const SizedBox.square(dimension: 48),
          ),
        );
        await tester.pumpAndSettle();
        final label = tester.getRect(header(EquipmentType.regulator));
        if (label.right > tester.getRect(row('reg')).left) continue;
        final title = tester.renderObject<RenderParagraph>(
          find.text('Cold water reg'),
        );
        expect(
          title.constraints.maxWidth,
          greaterThanOrEqualTo(DiveGearTreeView.minNameWidth),
          reason: 'at $width wide',
        );
      }
    });

    testWidgets('a spaced slash stays with the word before it', (tester) async {
      // No line may start with "/", so "galleggiante /" is one piece the
      // column must hold whole.
      await tester.pumpWidget(
        build(
          arrangement: grouped,
          locale: const Locale('it'),
          gear: gearLinksFor([
            item('arm', 'Arm', EquipmentType.floatArm),
          ], const []),
        ),
      );
      await tester.pumpAndSettle();
      const name = 'Braccio galleggiante / Galleggiante';
      expect(linesSpanned(tester, name, 8, 22), 1);
    });

    testWidgets('a label that would need more than three lines goes back '
        'to headings', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: build(
            arrangement: grouped,
            locale: const Locale('ja'),
            gear: gearLinksFor([
              item('teric', 'Teric black', EquipmentType.computer),
            ], const []),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.getRect(header(EquipmentType.computer));
      expect(label.bottom, lessThanOrEqualTo(tester.getRect(row('teric')).top));
    });

    testWidgets('a list too narrow for the column goes back to headings', (
      tester,
    ) async {
      // The edit card on a phone: the regulator is behind its template, so
      // its row carries update, expand and remove beside its name.
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        build(
          arrangement: grouped,
          gear: rig,
          onRemoveSubtree: (_) {},
          onRemovePart: (_) {},
          onUpdateAssembly: (_) {},
          template: grownTemplate,
          activeParts: const {'hose', 'first'},
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.getRect(header(EquipmentType.regulator));
      final tile = tester.getRect(row('reg'));
      expect(label.bottom, lessThanOrEqualTo(tile.top));
      expect(tester.getTopLeft(row('mask')).dx, tile.left);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the same edit card on a wide screen keeps the column', (
      tester,
    ) async {
      await tester.pumpWidget(
        build(
          arrangement: grouped,
          gear: rig,
          onRemoveSubtree: (_) {},
          onRemovePart: (_) {},
          onUpdateAssembly: (_) {},
          template: grownTemplate,
          activeParts: const {'hose', 'first'},
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.getRect(header(EquipmentType.regulator));
      final tile = tester.getRect(row('reg'));
      expect(label.right, lessThanOrEqualTo(tile.left));
    });
  });

  group('gear not owned (issue #3326)', () {
    List<GearLink> rented({
      String name = 'Avanti',
      String from = 'Reef Divers',
      EquipmentStatus status = EquipmentStatus.notOwned,
    }) => gearLinksFor([
      EquipmentItem(
        id: 'r1',
        name: name,
        type: EquipmentType.fins,
        status: status,
        isActive: status == EquipmentStatus.active,
        attributes: [
          if (from.isNotEmpty)
            EquipmentAttribute.curated(
              equipmentId: 'r1',
              key: EquipmentAttrKeys.borrowedFrom,
              valueText: from,
            ),
        ],
      ),
    ], const []);

    ServiceStatusIndicatorFor service(WidgetTester tester) =>
        tester.widget(find.byType(ServiceStatusIndicatorFor));

    testWidgets('it says so, and where it is from', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          gear: rented(),
          showServiceStatus: true,
          rowTrailing: (_) => const Icon(Icons.verified),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not owned'), findsOneWidget);
      expect(find.text('From Reef Divers'), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsOneWidget);
      expect(service(tester).enabled, isFalse);
    });

    testWidgets('with no From only the badge shows', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          gear: rented(from: ''),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not owned'), findsOneWidget);
      expect(find.textContaining('From'), findsNothing);
    });

    testWidgets('bought since, it reads like any other', (tester) async {
      await tester.pumpWidget(
        build(
          arrangement: flat,
          gear: rented(status: EquipmentStatus.active),
          showServiceStatus: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Avanti'), findsOneWidget);
      expect(find.text('Not owned'), findsNothing);
      expect(find.textContaining('From'), findsNothing);
      expect(service(tester).enabled, isTrue);
    });

    for (final arrangement in [flat, EquipmentArrangement.defaults]) {
      testWidgets('a long one fits a small phone with large text '
          '(grouped: ${arrangement.groupByType})', (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          build(
            arrangement: arrangement,
            gear: rented(
              name: 'Aqualung Pro HD with integrated weights, size XL',
              from: 'Blue Hole Dive Center and Technical Training Facility',
            ),
            onTap: (_) {},
            rowTrailing: (_) => const SizedBox.square(dimension: 48),
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Not owned'), findsOneWidget);
      });
    }
  });

  testWidgets('rows are compact', (tester) async {
    await tester.pumpWidget(build(arrangement: flat));
    await tester.pumpAndSettle();
    final tile = tester.widget<ListTile>(
      find.byKey(const ValueKey('gear-row-mask')),
    );
    expect(tile.dense, isTrue);
    expect(tile.visualDensity, VisualDensity.compact);
  });
}
