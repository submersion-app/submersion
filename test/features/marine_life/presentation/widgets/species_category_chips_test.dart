import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_category_chips.dart';

import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('renders All plus one chip per category', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SpeciesCategoryChips(selected: null, onSelected: (_) {}),
      ),
    );

    expect(
      find.byType(FilterChip),
      findsNWidgets(SpeciesCategory.values.length + 1),
    );
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Fish'), findsOneWidget);
    expect(find.text('Turtle'), findsOneWidget);
  });

  testWidgets('tapping a category reports it; tapping it again reports null', (
    tester,
  ) async {
    final received = <SpeciesCategory?>[];
    SpeciesCategory? selected;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: StatefulBuilder(
          builder: (context, setState) => SpeciesCategoryChips(
            selected: selected,
            onSelected: (category) {
              received.add(category);
              setState(() => selected = category);
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Fish'));
    await tester.pump();
    expect(received, [SpeciesCategory.fish]);

    await tester.tap(find.text('Fish'));
    await tester.pump();
    expect(received, [SpeciesCategory.fish, null]);
  });

  testWidgets('tapping All reports null', (tester) async {
    SpeciesCategory? received = SpeciesCategory.shark;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SpeciesCategoryChips(
          selected: SpeciesCategory.shark,
          onSelected: (category) => received = category,
        ),
      ),
    );

    await tester.tap(find.text('All'));
    await tester.pump();
    expect(received, isNull);
  });
  Future<void> pumpCounted(
    WidgetTester tester, {
    SpeciesCategory? selected,
    Map<SpeciesCategory, int> counts = const {
      SpeciesCategory.fish: 212,
      SpeciesCategory.shark: 4,
    },
    int allCount = 216,
    Widget? trailing,
    double width = 390,
    ValueChanged<SpeciesCategory?>? onSelected,
  }) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SpeciesCategoryChips(
          selected: selected,
          onSelected: onSelected ?? (_) {},
          counts: counts,
          allCount: allCount,
          trailing: trailing,
        ),
      ),
    );
  }

  testWidgets('with counts, each chip carries its number', (tester) async {
    await pumpCounted(tester);
    expect(find.text('All 216'), findsOneWidget);
    expect(find.text('Fish 212'), findsOneWidget);
    expect(find.text('Shark 4'), findsOneWidget);
  });

  testWidgets('a category with none is not drawn', (tester) async {
    await pumpCounted(
      tester,
      counts: const {SpeciesCategory.fish: 212, SpeciesCategory.shark: 0},
    );
    expect(find.byType(FilterChip), findsNWidgets(2));
    expect(find.textContaining('Shark'), findsNothing);
    expect(find.textContaining('Turtle'), findsNothing);
  });

  testWidgets('the selected category stays drawn at zero', (tester) async {
    SpeciesCategory? received = SpeciesCategory.shark;
    await pumpCounted(
      tester,
      selected: SpeciesCategory.shark,
      counts: const {SpeciesCategory.fish: 3},
      onSelected: (category) => received = category,
    );
    expect(find.text('Shark 0'), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Shark 0'))
          .selected,
      isTrue,
    );
    // Tapping it again is the way out.
    await tester.tap(find.text('Shark 0'));
    expect(received, isNull);
  });

  testWidgets('the trailing chip comes last', (tester) async {
    await pumpCounted(
      tester,
      trailing: const Chip(key: ValueKey('trailing'), label: Text('Extra')),
    );
    final last = tester.getTopLeft(find.byKey(const ValueKey('trailing'))).dx;
    expect(last, greaterThan(tester.getTopLeft(find.text('Shark 4')).dx));
  });

  testWidgets('one species: All and one category, nothing overflows at 320', (
    tester,
  ) async {
    await pumpCounted(
      tester,
      counts: const {SpeciesCategory.fish: 1},
      allCount: 1,
      width: 320,
    );
    expect(find.byType(FilterChip), findsNWidgets(2));
    expect(find.text('All 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a category with only groups keeps a chip without a number '
      '(issue #5692)', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: SpeciesCategoryChips(
          selected: null,
          onSelected: (_) {},
          counts: const {SpeciesCategory.fish: 2},
          uncounted: const {SpeciesCategory.turtle},
          allCount: 2,
        ),
      ),
    );
    expect(find.text('Fish 2'), findsOneWidget);
    expect(find.text('Turtle'), findsOneWidget);
    expect(find.byType(FilterChip), findsNWidgets(3));
  });
}
