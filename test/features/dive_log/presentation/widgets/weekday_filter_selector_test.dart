import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/localizations/week_start_material_localizations.dart';
import 'package:submersion/features/dive_log/presentation/widgets/weekday_filter_selector.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';

Future<BuildContext> _pump(
  WidgetTester tester, {
  required List<int> selected,
  required ValueChanged<List<int>> onChanged,
  Locale locale = const Locale('en'),
}) async {
  late BuildContext capturedContext;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            capturedContext = context;
            return WeekdayFilterSelector(
              selectedWeekdays: selected,
              onChanged: onChanged,
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return capturedContext;
}

/// The day chips, without the row's leading All chip.
final _dayChips = find.byElementPredicate(
  (e) =>
      e.widget is FilterChip &&
      e.findAncestorWidgetOfExactType<AllFilterChip>() == null,
);

bool _allSelected(WidgetTester tester) => tester
    .widget<FilterChip>(
      find.descendant(
        of: find.byKey(WeekdayFilterSelector.allChipKey),
        matching: find.byType(FilterChip),
      ),
    )
    .selected;

void main() {
  testWidgets('renders all seven weekdays as chips', (tester) async {
    await _pump(tester, selected: const [], onChanged: (_) {});

    expect(_dayChips, findsNWidgets(7));
  });

  testWidgets('leads with an All chip, ticked when no day is chosen', (
    tester,
  ) async {
    await _pump(tester, selected: const [], onChanged: (_) {});

    expect(_allSelected(tester), isTrue);
    expect(
      tester.getTopLeft(find.byKey(WeekdayFilterSelector.allChipKey)).dx,
      lessThan(tester.getTopLeft(_dayChips.first).dx),
    );
  });

  testWidgets('All clears the chosen days in one tap', (tester) async {
    List<int>? result;
    await _pump(
      tester,
      selected: const [1, 3],
      onChanged: (weekdays) => result = weekdays,
    );

    expect(_allSelected(tester), isFalse);
    await tester.tap(find.byKey(WeekdayFilterSelector.allChipKey));
    await tester.pumpAndSettle();

    expect(result, isEmpty);
  });

  testWidgets('orders chips starting from the locale week start', (
    tester,
  ) async {
    final context = await _pump(tester, selected: const [], onChanged: (_) {});

    final materialLocalizations = MaterialLocalizations.of(context);
    final firstWeekday = materialLocalizations.firstDayOfWeekIndex == 0
        ? 7
        : materialLocalizations.firstDayOfWeekIndex;
    final expectedFirstLabel = weekdayAbbreviation(context, firstWeekday);

    final firstChip = tester.widget<FilterChip>(_dayChips.first);
    final labelText = (firstChip.label as Text).data;

    expect(labelText, expectedFirstLabel);
  });

  testWidgets('a Monday-first locale starts the row on Monday', (tester) async {
    // The default `en` (en_US) locale is Sunday-first, so it only ever
    // exercises one branch of the week-start conversion. German is
    // Monday-first, which is the other branch.
    final context = await _pump(
      tester,
      selected: const [],
      onChanged: (_) {},
      locale: const Locale('de'),
    );

    // Guards the premise of this test rather than the widget: if the bundled
    // German data ever changed its week start, the assertion below would pass
    // for the wrong reason.
    expect(MaterialLocalizations.of(context).firstDayOfWeekIndex, 1);

    final firstChip = tester.widget<FilterChip>(_dayChips.first);
    expect(
      (firstChip.label as Text).data,
      weekdayAbbreviation(context, DateTime.monday),
    );
  });

  testWidgets('marks selected weekdays as selected chips', (tester) async {
    await _pump(tester, selected: const [1], onChanged: (_) {});

    final chips = tester.widgetList<FilterChip>(_dayChips);
    final selectedCount = chips.where((c) => c.selected).length;

    expect(selectedCount, 1);
  });

  testWidgets('tapping an unselected chip adds its weekday', (tester) async {
    List<int>? result;
    await _pump(
      tester,
      selected: const [],
      onChanged: (weekdays) => result = weekdays,
    );

    await tester.tap(_dayChips.first);
    await tester.pumpAndSettle();

    expect(result, hasLength(1));
  });

  testWidgets('tapping a selected chip removes its weekday', (tester) async {
    List<int>? result;
    await _pump(
      tester,
      selected: const [1, 2, 3, 4, 5, 6, 7],
      onChanged: (weekdays) => result = weekdays,
    );

    await tester.tap(_dayChips.first);
    await tester.pumpAndSettle();

    expect(result, hasLength(6));
  });

  testWidgets('follows the diver\'s first day over the language (#4232)', (
    tester,
  ) async {
    // English alone starts on Sunday; the diver chose Saturday.
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          WeekStartMaterialLocalizationsDelegate(DateTime.saturday),
          ...AppLocalizations.localizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return WeekdayFilterSelector(
                selectedWeekdays: const [],
                onChanged: (_) {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final labels = [
      for (final chip in tester.widgetList<FilterChip>(_dayChips))
        (chip.label as Text).data,
    ];
    expect(labels, [
      for (final day in [6, 7, 1, 2, 3, 4, 5])
        weekdayAbbreviation(context, day),
    ]);
  });
}
