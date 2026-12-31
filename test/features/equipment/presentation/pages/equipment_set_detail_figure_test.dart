import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/features/equipment/figure/presentation/diver_figure.dart';
import 'package:submersion/features/equipment/figure/presentation/figure_number_badge.dart';
import 'package:submersion/features/equipment/figure/presentation/figure_palette_theme.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_set_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The set page shows the figure above its list and numbers the list as the
/// legend, so a label and its row always agree.
void main() {
  EquipmentItem gear(String id, String name, EquipmentType type) =>
      EquipmentItem(id: id, name: name, type: type);

  Future<void> pump(
    WidgetTester tester,
    List<EquipmentItem> items, {
    double width = 900,
    double height = 2400,
    bool showFigure = true,
    Future<ComponentsIndex>? components,
    AsyncValue<ComponentsIndex>? componentsState,
    List<EquipmentItem>? allGear,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final set = EquipmentSet(
      id: 's1',
      name: 'Reef set',
      equipmentIds: [for (final item in items) item.id],
      items: items,
      showFigure: showFigure,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentSetProvider.overrideWith((ref, id) async => set),
          equipmentSetGeofencesProvider.overrideWith((ref, id) async => []),
          equipmentArrangementProvider.overrideWithValue(
            EquipmentArrangement.defaults.copyWith(groupByType: false),
          ),
          if (componentsState != null)
            equipmentComponentsIndexProvider.overrideWithValue(componentsState)
          else
            equipmentComponentsIndexProvider.overrideWith(
              (ref) =>
                  components ??
                  Future.value(ComponentsIndex.fromRows(const [])),
            ),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          if (allGear != null)
            allEquipmentProvider.overrideWith((ref) async => allGear),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const EquipmentSetDetailPage(setId: 's1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final three = [
    gear('m', 'Hollis M1', EquipmentType.mask),
    gear('b', 'Hollis SMS75', EquipmentType.bcd),
    gear('f', 'Jet Fins', EquipmentType.fins),
  ];

  // A backup light hung off the BCD: a child item, so it has a row but no
  // number of its own.
  final withChild = [
    ...three,
    const EquipmentItem(
      id: 'l',
      name: 'Backup light',
      type: EquipmentType.light,
      parentEquipmentId: 'b',
    ),
  ];

  /// Where [name] starts in its list row (the wide figure also names items,
  /// but not inside a ListTile).
  double nameX(WidgetTester tester, String name) => tester
      .getTopLeft(
        find.descendant(of: find.byType(ListTile), matching: find.text(name)),
      )
      .dx;

  testWidgets('with the figure on, numbered and child names line up', (
    tester,
  ) async {
    // Numbered rows lead with a badge; a child row keeps the badge's room so
    // its name does not sit further left.
    await pump(tester, withChild);
    expect(find.byType(FigureNumberBadge), findsNWidgets(6));
    expect(nameX(tester, 'Backup light'), nameX(tester, 'Hollis SMS75'));
  });

  testWidgets('with large text, numbered and child names still line up', (
    tester,
  ) async {
    // The badge grows with the diver's text size, so the room a child row
    // keeps must grow with it.
    await pump(tester, withChild, textScale: 3);
    expect(nameX(tester, 'Backup light'), nameX(tester, 'Hollis SMS75'));
  });

  testWidgets('with the figure off, a name sits right after its icon', (
    tester,
  ) async {
    // No figure, no numbers, and no empty room kept for them either.
    await pump(tester, withChild, showFigure: false);
    for (final name in ['Backup light', 'Hollis SMS75']) {
      final row = find.ancestor(
        of: find.text(name),
        matching: find.byType(ListTile),
      );
      final icon = tester.getTopRight(
        find.descendant(of: row, matching: find.byType(CircleAvatar)),
      );
      expect(nameX(tester, name) - icon.dx, 16, reason: name);
    }
  });

  testWidgets('the figure appears with one label and one row badge per item', (
    tester,
  ) async {
    await pump(tester, three);
    expect(find.byType(DiverFigure), findsOneWidget);
    expect(find.byType(FigureNumberBadge), findsNWidgets(6));
    expect(find.bySemanticsLabel('Reef set, 3 items'), findsOneWidget);
    // Numbers follow the diver's arrangement, so the test reads the number
    // from the label rather than assuming the input order.
    expect(
      find.bySemanticsLabel(RegExp(r'^[1-3], BCD, Hollis SMS75$')),
      findsOneWidget,
    );
  });

  testWidgets('with the figure off, the page shows no figure and no numbers', (
    tester,
  ) async {
    await pump(tester, three, showFigure: false);
    expect(find.byType(DiverFigure), findsNothing);
    expect(find.byType(FigureNumberBadge), findsNothing);
    expect(find.text('Hollis SMS75'), findsOneWidget);
  });

  testWidgets('no items, no figure', (tester) async {
    await pump(tester, const []);
    expect(find.byType(DiverFigure), findsNothing);
  });

  testWidgets('tapping a label selects its row and the row badge', (
    tester,
  ) async {
    await pump(tester, three);
    await tester.tap(find.byKey(const ValueKey('figure-label-b')));
    await tester.pump();
    final selected = tester
        .widgetList<FigureNumberBadge>(find.byType(FigureNumberBadge))
        .where((b) => b.selected)
        .toList();
    // The label and its legend row, carrying the same number.
    expect(selected.length, 2);
    expect(selected.map((b) => b.number).toSet().length, 1);
    // The highlight clears on its own.
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester
          .widgetList<FigureNumberBadge>(find.byType(FigureNumberBadge))
          .any((b) => b.selected),
      isFalse,
    );
  });

  testWidgets('the flashed row takes the contrast-derived highlight', (
    tester,
  ) async {
    await pump(tester, three);
    await tester.tap(find.byKey(const ValueKey('figure-label-b')));
    await tester.pump();
    final context = tester.element(find.byType(DiverFigure));
    final highlight = figureHighlightFor(Theme.of(context).colorScheme);
    final tile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('Hollis SMS75'),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile.textColor, highlight.onFill);
    final card = tester.widget<Card>(
      find.ancestor(of: find.byWidget(tile), matching: find.byType(Card)),
    );
    expect(card.color, highlight.fill);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets("on a phone, tapping a back item's badge shows the back", (
    tester,
  ) async {
    await pump(tester, three, width: 390);
    expect(find.text('Front · 2'), findsOneWidget);
    expect(find.text('Back · 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('figure-label-b')), findsNothing);
    final bcdRow = find.ancestor(
      of: find.text('Hollis SMS75'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: bcdRow, matching: find.byType(FigureNumberBadge)),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('figure-label-b')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the wide figure names every item', (tester) async {
    await pump(tester, three);
    expect(find.text('Hollis M1'), findsNWidgets(2)); // the label and the row
    expect(find.text('Jet Fins'), findsNWidgets(2));
  });

  testWidgets('a tray item shows the carried heading', (tester) async {
    await pump(tester, [...three, gear('t', 'Wrench', EquipmentType.tool)]);
    expect(find.text('Also carried'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^[1-4], Tool, Wrench$')),
      findsOneWidget,
    );
  });

  testWidgets('the figure waits for the parts index before numbering', (
    tester,
  ) async {
    // Until the index loads, assembly parts would count as items of their
    // own and be numbered, then vanish and renumber everything.
    final index = Completer<ComponentsIndex>();
    await pump(tester, three, components: index.future);
    expect(find.byType(DiverFigure), findsNothing);
    expect(find.byType(FigureNumberBadge), findsNothing);

    index.complete(ComponentsIndex.fromRows(const []));
    await tester.pumpAndSettle();
    expect(find.byType(DiverFigure), findsOneWidget);
  });

  testWidgets('a tank taken from a retired twin set is an item of its own '
      '(#5745)', (tester) async {
    final items = [
      ...three,
      const EquipmentItem(
        id: 'twin',
        name: 'Steel twin',
        type: EquipmentType.tank,
        status: EquipmentStatus.retired,
      ),
      gear('left', 'Sidemount left', EquipmentType.tank),
    ];
    await pump(
      tester,
      items,
      allGear: items,
      components: Future.value(
        ComponentsIndex.fromRows([
          EquipmentComponent(
            id: 'e1',
            parentEquipmentId: 'twin',
            componentEquipmentId: 'left',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ]),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^[1-5], Cylinder, Sidemount left$')),
      findsOneWidget,
    );
  });

  testWidgets('a camera tray draws its housing and light, under one number '
      '(#5922)', (tester) async {
    final tray = gear('tray', 'Camera tray', EquipmentType.trayHandle);
    final housing = gear('housing', 'Housing', EquipmentType.housing);
    final light = gear('light', 'Video light', EquipmentType.videoLight);
    EquipmentComponent edge(String id, String part) => EquipmentComponent(
      id: id,
      parentEquipmentId: 'tray',
      componentEquipmentId: part,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    // The set lists the tray and, ticked, its housing; the light comes from
    // the diver's gear through the tray's parts.
    await pump(
      tester,
      [...three, tray, housing],
      allGear: [...three, tray, housing, light],
      components: Future.value(
        ComponentsIndex.fromRows([edge('e1', 'housing'), edge('e2', 'light')]),
      ),
    );
    expect(find.byKey(const ValueKey('figure-label-housing')), findsOneWidget);
    expect(find.byKey(const ValueKey('figure-label-light')), findsOneWidget);
    Finder badgeIn(String name) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
      matching: find.byType(FigureNumberBadge),
    );
    expect(badgeIn('Camera tray'), findsOneWidget);
    // A listed part is drawn for its assembly: its row keeps no badge of
    // its own, as any assembly part's row.
    expect(badgeIn('Housing'), findsNothing);
  });

  testWidgets('a rebuild reuses the composed figure', (tester) async {
    await pump(tester, three);
    final before = tester.widget<DiverFigure>(find.byType(DiverFigure)).model;
    await tester.tap(find.byKey(const ValueKey('figure-label-b')));
    await tester.pump();
    final after = tester.widget<DiverFigure>(find.byType(DiverFigure)).model;
    expect(identical(before, after), isTrue);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('tapping a row badge far down the list brings the figure back', (
    tester,
  ) async {
    const types = [
      EquipmentType.mask,
      EquipmentType.regulator,
      EquipmentType.bcd,
      EquipmentType.fins,
      EquipmentType.computer,
      EquipmentType.light,
      EquipmentType.weights,
      EquipmentType.tank,
      EquipmentType.smb,
      EquipmentType.reel,
      EquipmentType.knife,
      EquipmentType.hood,
    ];
    final many = [
      for (var i = 0; i < types.length; i++) gear('i$i', 'Item $i', types[i]),
    ];
    await pump(tester, many, width: 390, height: 700);
    final lastRow = find.ancestor(
      of: find.text('Item 11'),
      matching: find.byType(ListTile),
    );
    await tester.scrollUntilVisible(
      lastRow,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.getRect(find.byType(DiverFigure)).bottom,
      lessThan(0),
      reason: 'the figure has scrolled off the top',
    );

    await tester.tap(
      find.descendant(of: lastRow, matching: find.byType(FigureNumberBadge)),
    );
    await tester.pumpAndSettle();

    final figure = tester.getRect(find.byType(DiverFigure));
    expect(figure.overlaps(const Rect.fromLTWH(0, 0, 390, 700)), isTrue);
  });

  testWidgets('a failed parts index still shows the figure', (tester) async {
    await pump(
      tester,
      three,
      componentsState: AsyncValue.error(
        StateError('unreadable components'),
        StackTrace.empty,
      ),
    );
    expect(find.byType(DiverFigure), findsOneWidget);
  });
}
