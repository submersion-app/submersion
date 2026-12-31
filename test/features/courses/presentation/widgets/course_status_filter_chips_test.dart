import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/courses/domain/models/course_filter_state.dart';
import 'package:submersion/features/courses/presentation/widgets/course_status_filter_chips.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    bool inBar = false,
    CourseStatusFilter status = CourseStatusFilter.all,
    ValueChanged<CourseStatusFilter>? onSelected,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CourseStatusFilterChips(
            status: status,
            onSelected: onSelected ?? (_) {},
            inBar: inBar,
          ),
        ),
      ),
    );
  }

  Iterable<FilterChip> chips(WidgetTester tester) =>
      tester.widgetList<FilterChip>(find.byType(FilterChip));

  testWidgets('over the list the chips keep their stock look', (tester) async {
    await pump(tester);

    expect(chips(tester), hasLength(3));
    for (final chip in chips(tester)) {
      expect(chip.backgroundColor, isNull);
    }
  });

  // An unselected chip has no fill: on Tropical light's teal bar its label
  // read at about 1.9:1 (#5947).
  testWidgets('on the app bar every chip has the page surface as its fill', (
    tester,
  ) async {
    await pump(tester, inBar: true);

    final surface = Theme.of(
      tester.element(find.byType(CourseStatusFilterChips)),
    ).colorScheme.surface;
    for (final chip in chips(tester)) {
      expect(chip.backgroundColor, surface);
    }
  });

  testWidgets('a tap on another status selects it, the selected one stays', (
    tester,
  ) async {
    final picked = <CourseStatusFilter>[];
    await pump(tester, onSelected: picked.add);

    await tester.tap(find.text('Completed'));
    await tester.tap(find.text('All'));
    expect(picked, [CourseStatusFilter.completed]);
  });

  group('asInline', () {
    Future<SectionHeaderInline> measure(
      WidgetTester tester,
      double textScale,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, inBar: true);
      final element = tester.element(find.byType(CourseStatusFilterChips));
      return tester
          .widget<CourseStatusFilterChips>(find.byType(CourseStatusFilterChips))
          .asInline(element);
    }

    testWidgets('holds the widest chip whole, at least a touch target high', (
      tester,
    ) async {
      final inline = await measure(tester, 1);

      final widest = chips(tester)
          .map((chip) => tester.getSize(find.byWidget(chip)).width)
          .reduce((a, b) => a > b ? a : b);
      expect(inline.minWidth, greaterThanOrEqualTo(widest));
      expect(inline.height, greaterThanOrEqualTo(kMinInteractiveDimension));
      expect(inline.child, isA<CourseStatusFilterChips>());
    });

    testWidgets('grows with the text scale', (tester) async {
      final small = await measure(tester, 1);
      final large = await measure(tester, 2);

      expect(large.minWidth, greaterThan(small.minWidth));
      expect(large.height, greaterThan(small.height));
    });
  });
}
