import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/simple_plan_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier({DepthUnit depthUnit = DepthUnit.meters})
    : super(AppSettings(depthUnit: depthUnit));

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  /// What a sync does when the diver switched units on another device.
  void receiveDepthUnit(DepthUnit unit) =>
      state = state.copyWith(depthUnit: unit);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _field(String label) => find.descendant(
  of: find.widgetWithText(PlanNumberField, label),
  matching: find.byType(TextField),
);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

bool _hasError(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).decoration?.errorText != null;

bool _createEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SimplePlanDialog)));

Widget _harness({
  DepthUnit depthUnit = DepthUnit.meters,
  Locale locale = const Locale('en'),
}) => testApp(
  locale: locale,
  overrides: [
    settingsProvider.overrideWith(
      (ref) => _TestSettingsNotifier(depthUnit: depthUnit),
    ),
  ],
  child: const SimplePlanDialog(),
);

void main() {
  testWidgets('quick plan takes depth and time as number boxes', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    expect(find.byType(Slider), findsNothing);
    expect(find.byType(PlanNumberField), findsNWidgets(2));
    expect(_text(tester, 'Depth:'), '18');
    expect(_text(tester, 'Time:'), '45');
    expect(find.text('m'), findsOneWidget);
    expect(find.text('min'), findsOneWidget);
  });

  testWidgets('typed depth and time reach the created plan', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SimplePlanDialog)),
    );

    await tester.enterText(_field('Depth:'), '25');
    await tester.enterText(_field('Time:'), '30');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.any((s) => s.targetDepth == 25), isTrue);
    expect(
      segments.any((s) => s.targetDepth == 25 && s.durationSeconds == 30 * 60),
      isTrue,
    );
  });

  testWidgets('depth box works in the diver depth unit', (tester) async {
    await tester.pumpWidget(_harness(depthUnit: DepthUnit.feet));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SimplePlanDialog)),
    );

    // 18 m seeded as whole feet.
    expect(_text(tester, 'Depth:'), '59');
    expect(find.text('ft'), findsOneWidget);

    await tester.enterText(_field('Depth:'), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(
      segments.map((s) => s.targetDepth),
      contains(closeTo(100 / 3.28084, 0.01)),
    );
  });

  testWidgets('a deep dive typed in the quick plan is the dive planned', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);

    await tester.enterText(_field('Depth:'), '100');
    await tester.enterText(_field('Time:'), '20');
    await tester.pumpAndSettle();
    expect(_hasError(tester, 'Depth:'), isFalse);
    expect(find.text('Descent to 100.0m'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.single.targetDepth, 100);
    expect(segments.single.durationSeconds, 20 * 60);
  });

  testWidgets('both boxes show the band they take', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    expect(find.text('5 to 150 m'), findsOneWidget);
    // 18 m at 18 m/min is a minute down, plus the minute at depth.
    expect(find.text('2 to 120 min'), findsOneWidget);
  });

  // #6016: a depth outside the band used to be clamped to its nearest end, so
  // Create planned a different dive from the one typed.
  testWidgets('a depth outside the band is refused, never clamped', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);

    await tester.enterText(_field('Depth:'), '151');
    await tester.pumpAndSettle();
    expect(_hasError(tester, 'Depth:'), isTrue);
    expect(find.text('Quick plan takes 5 to 150 m'), findsOneWidget);
    expect(_createEnabled(tester), isFalse);

    // Leaving the box keeps what was typed and the message with it.
    await tester.tap(_field('Time:'));
    await tester.pumpAndSettle();
    expect(_text(tester, 'Depth:'), '151');
    expect(_hasError(tester, 'Depth:'), isTrue);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.byType(SimplePlanDialog), findsOneWidget);
    expect(container.read(divePlanNotifierProvider).segments, isEmpty);

    // Correcting the depth lets the plan through.
    await tester.enterText(_field('Depth:'), '150');
    await tester.pumpAndSettle();
    expect(_hasError(tester, 'Depth:'), isFalse);
    expect(_createEnabled(tester), isTrue);
  });

  // Deleting the 1 of 100 on the way to 200 leaves "00", which reads as 0.
  testWidgets('a leading zero is left alone while the depth is being edited', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    await tester.enterText(_field('Depth:'), '100');
    await tester.pumpAndSettle();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '00',
        selection: TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pumpAndSettle();

    final controller = tester.widget<TextField>(_field('Depth:')).controller!;
    expect(controller.text, '00');
    expect(controller.selection.baseOffset, 0);
    expect(_hasError(tester, 'Depth:'), isTrue);
  });

  // Backspacing passes through "1" and "4", which are not what the diver
  // wanted either: an emptied box stands for the value from before the edit.
  testWidgets('a box emptied by backspace goes back to its earlier value', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);

    for (final text in ['1', '']) {
      await tester.enterText(_field('Depth:'), text);
      await tester.pumpAndSettle();
    }
    expect(_hasError(tester, 'Depth:'), isFalse);
    expect(find.text('Descent to 18.0m'), findsOneWidget);
    for (final text in ['4', '']) {
      await tester.enterText(_field('Time:'), text);
      await tester.pumpAndSettle();
    }
    // Moving to the time box refilled the depth.
    expect(_text(tester, 'Depth:'), '18');

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.single.targetDepth, 18);
    expect(segments.single.durationSeconds, 45 * 60);
  });

  // The earlier value is a number in the display unit: 18 m put back after a
  // switch to feet would plan 18 ft.
  testWidgets('an emptied depth keeps its depth when the unit has changed', (
    tester,
  ) async {
    // The switch can land before the box is emptied, or while it is empty and
    // before the next digits are typed and deleted.
    for (final edits in [
      [''],
      ['', '1', ''],
    ]) {
      await tester.pumpWidget(
        KeyedSubtree(key: ValueKey(edits.length), child: _harness()),
      );
      await tester.pumpAndSettle();
      final container = _container(tester);
      await tester.tap(_field('Depth:'));
      if (edits.length > 1) await tester.enterText(_field('Depth:'), '');
      await tester.pumpAndSettle();

      (container.read(settingsProvider.notifier) as _TestSettingsNotifier)
          .receiveDepthUnit(DepthUnit.feet);
      await tester.pumpAndSettle();
      for (final text in edits) {
        await tester.enterText(_field('Depth:'), text);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      final segments = container.read(divePlanNotifierProvider).segments;
      expect(
        segments.single.targetDepth,
        closeTo(18, 0.01),
        reason: 'after $edits',
      );
    }
  });

  testWidgets('a bottom time outside the band is refused, never clamped', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await tester.enterText(_field('Time:'), '200');
    await tester.pumpAndSettle();

    expect(_hasError(tester, 'Time:'), isTrue);
    expect(find.text('Quick plan takes 2 to 120 min'), findsOneWidget);
    expect(_createEnabled(tester), isFalse);

    // A depth typed next must not rewrite the refused time.
    await tester.enterText(_field('Depth:'), '100');
    await tester.pumpAndSettle();
    expect(_text(tester, 'Time:'), '200');
    expect(_createEnabled(tester), isFalse);
  });

  // Text that is no whole number leaves the dialog on the value from before
  // the edit, so creating a plan from it would swap the dive just as silently.
  testWidgets('Create stays off while a box is unreadable', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    for (final label in ['Depth:', 'Time:']) {
      await tester.enterText(_field(label), '30.5');
      await tester.pumpAndSettle();
      expect(_text(tester, label), '30.5');
      expect(_hasError(tester, label), isTrue);
      expect(_createEnabled(tester), isFalse, reason: label);

      // Leaving the box corrects nothing.
      await tester.tap(_field(label == 'Time:' ? 'Depth:' : 'Time:'));
      await tester.pumpAndSettle();
      expect(_text(tester, label), '30.5');
      expect(_createEnabled(tester), isFalse, reason: label);

      // Emptying it does: an empty box stands for its earlier value.
      await tester.enterText(_field(label), '');
      await tester.pumpAndSettle();
      expect(_createEnabled(tester), isTrue, reason: label);

      await tester.enterText(_field(label), '30.5');
      await tester.enterText(_field(label), '30');
      await tester.pumpAndSettle();
      expect(_createEnabled(tester), isTrue, reason: label);
    }
  });

  testWidgets('a unit change leaves an unreadable depth to be corrected', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);
    await tester.enterText(_field('Depth:'), '30.5');
    await tester.pumpAndSettle();

    (container.read(settingsProvider.notifier) as _TestSettingsNotifier)
        .receiveDepthUnit(DepthUnit.feet);
    await tester.pumpAndSettle();
    expect(_text(tester, 'Depth:'), '30.5');
    expect(_hasError(tester, 'Depth:'), isTrue);
    expect(_createEnabled(tester), isFalse);

    await tester.enterText(_field('Depth:'), '100');
    await tester.pumpAndSettle();
    expect(_createEnabled(tester), isTrue);
  });

  // The bottom time includes the descent (#5183), so it must outlast it or
  // the plan has no bottom at all.
  testWidgets('the bottom time cannot be shorter than the descent', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);
    // 40 m at 5 m/min is an 8 min descent, so 9 min is the shortest:
    // a full minute at depth.
    container.read(divePlanNotifierProvider.notifier).updateRates(descent: 5);
    await tester.pumpAndSettle();

    await tester.enterText(_field('Time:'), '8');
    await tester.enterText(_field('Depth:'), '40');
    await tester.pumpAndSettle();
    // The depth moved the band past the time already in the box.
    expect(_text(tester, 'Time:'), '8');
    expect(_hasError(tester, 'Time:'), isTrue);
    expect(find.text('Quick plan takes 9 to 120 min'), findsOneWidget);
    expect(_createEnabled(tester), isFalse);

    await tester.enterText(_field('Time:'), '9');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.single.durationSeconds, 9 * 60);
  });

  testWidgets('a descent longer than the usual limit still has a bottom time', (
    tester,
  ) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = _container(tester);
    container.read(divePlanNotifierProvider.notifier).updateRates(descent: 1);
    await tester.pumpAndSettle();

    // 150 m at 1 m/min takes 150 min, past the 120 min limit.
    await tester.enterText(_field('Depth:'), '150');
    await tester.enterText(_field('Time:'), '151');
    await tester.pumpAndSettle();
    expect(_hasError(tester, 'Time:'), isFalse);
    expect(_createEnabled(tester), isTrue);
  });

  testWidgets('the shortest bottom time is the descent rule alone, as in '
      'the deco calculator', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SimplePlanDialog)),
    );

    // 18 m at 18 m/min takes 1 min, so 2 min is the shortest.
    await tester.enterText(_field('Time:'), '2');
    await tester.pumpAndSettle();
    expect(_hasError(tester, 'Time:'), isFalse);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments.single.durationSeconds, 2 * 60);
  });

  testWidgets('imperial depth band never admits a depth outside 5-150 m', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(depthUnit: DepthUnit.feet));
    await tester.pumpAndSettle();
    expect(find.text('17 to 492 ft'), findsOneWidget);

    // 5 m is 16.4 ft and 150 m is 492.1 ft: the whole-foot bounds narrow
    // inward to 17 and 492, so 16 ft (4.88 m) and 493 ft (150.3 m) are out.
    for (final (depth, refused) in [
      ('16', true),
      ('17', false),
      ('493', true),
      ('492', false),
    ]) {
      await tester.enterText(_field('Depth:'), depth);
      await tester.pumpAndSettle();
      expect(_hasError(tester, 'Depth:'), refused, reason: '$depth ft');
      expect(_createEnabled(tester), !refused, reason: '$depth ft');
    }
  });

  testWidgets('fits a phone with the keyboard open and both boxes refused', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(depthUnit: DepthUnit.feet));
    await tester.pumpAndSettle();

    await tester.enterText(_field('Depth:'), '900');
    await tester.enterText(_field('Time:'), '900');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('the minute unit follows the app language', (tester) async {
    await tester.pumpWidget(_harness(locale: const Locale('de')));
    await tester.pumpAndSettle();

    expect(find.text('Min.'), findsOneWidget);
    expect(find.text('min'), findsNothing);
  });
}
