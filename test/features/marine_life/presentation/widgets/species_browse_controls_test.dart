import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/seen_species_filter.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_browse_controls.dart';

import '../../../../helpers/test_app.dart';

Future<void> _pump(
  WidgetTester tester, {
  SpeciesGroupBy groupBy = SpeciesGroupBy.none,
  SeenSpeciesSort sort = SeenSpeciesSort.mostDives,
  bool grid = true,
  ValueChanged<SeenSpeciesSort>? onSort,
  ValueChanged<SpeciesGroupBy>? onGroupBy,
  ValueChanged<bool>? onGrid,
  Locale locale = const Locale('en'),
}) => tester.pumpWidget(
  testApp(
    locale: locale,
    child: SpeciesBrowseControls(
      groupBy: groupBy,
      grid: grid,
      sort: sort,
      onGroupBy: onGroupBy ?? (_) {},
      onGrid: onGrid ?? (_) {},
      onSort: onSort ?? (_) {},
    ),
  ),
);

void main() {
  testWidgets('the sort menu says it sorts, and by what', (tester) async {
    SeenSpeciesSort? picked;
    await _pump(tester, onSort: (sort) => picked = sort);
    expect(find.text('Sort: Most dives'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('species_sort_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name').last);
    await tester.pumpAndSettle();
    expect(picked, SeenSpeciesSort.name);
  });

  testWidgets('the group menu says it groups, and by what', (tester) async {
    SpeciesGroupBy? picked;
    await _pump(tester, onGroupBy: (by) => picked = by);
    expect(find.text('Group: None'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('species_group_by_menu')));
    await tester.pumpAndSettle();
    // The grouping by category is the chips' job now.
    expect(find.text('Category'), findsNothing);
    for (final label in ['No grouping', 'Year first seen', 'Trip', 'Site']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    expect(picked, SpeciesGroupBy.trip);
  });

  testWidgets('a grouping shows in the label', (tester) async {
    await _pump(tester, groupBy: SpeciesGroupBy.firstSeen);
    expect(find.text('Group: Year first seen'), findsOneWidget);
  });

  // Wide enough for both labels in the test font (each glyph a full em),
  // as an ordinary phone is in the app's: the row must not give a third of
  // itself to empty space and cut them.
  testWidgets('both labels show in full where they fit', (tester) async {
    tester.view.physicalSize = const Size(600, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    for (final label in ['Sort: Most dives', 'Group: None']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
    }
  });

  testWidgets('no count line and no chip: the chips row carries those', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    expect(find.textContaining('species'), findsNothing);
  });

  testWidgets('the switch names the other view', (tester) async {
    bool? asGrid;
    await _pump(tester, onGrid: (grid) => asGrid = grid);
    expect(find.byTooltip('Show as list'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('species_view_toggle')));
    expect(asGrid, isFalse);

    await _pump(tester, grid: false);
    expect(find.byTooltip('Show as cards'), findsOneWidget);
  });

  // The narrow and large-text end: a small phone, German labels and the
  // longest values must all stay on one row, the labels giving way.
  for (final (width, scale, locale) in [
    (390.0, 1.3, 'en'),
    (320.0, 1.0, 'en'),
    (320.0, 2.0, 'en'),
    (360.0, 1.3, 'de'),
    (390.0, 1.5, 'de'),
    (280.0, 1.0, 'de'),
  ]) {
    testWidgets('fits $width wide at text scale $scale ($locale)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(
        tester,
        groupBy: SpeciesGroupBy.firstSeen,
        sort: SeenSpeciesSort.recentlySeen,
        locale: Locale(locale),
      );
      expect(tester.takeException(), isNull);
      // The view toggle, last in the row, is fully on screen.
      final toggle = tester.getRect(
        find.byKey(const ValueKey('species_view_toggle')),
      );
      expect(toggle.right, lessThanOrEqualTo(width));
      for (final key in ['species_sort_menu', 'species_group_by_menu']) {
        final label = tester.widget<Text>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Text),
          ),
        );
        expect(label.maxLines, 1);
        expect(label.overflow, TextOverflow.ellipsis);
      }
    });
  }
}
