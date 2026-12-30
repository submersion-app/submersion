import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_pressure_bar_chart.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_gas_row.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_tissue_readout.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_database.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(tearDownTestDatabase);

  Widget harness() => testApp(
    overrides: [
      ...plannerResultsInline(),
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      currentDiverIdProvider.overrideWith(
        (ref) => MockCurrentDiverIdNotifier(),
      ),
    ],
    locale: const Locale('en'),
    child: const PlanCanvasPage(),
  );

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  void seed(WidgetTester tester) {
    ProviderScope.containerOf(tester.element(find.byType(PlanCanvasPage)))
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
  }

  testWidgets('small keyboard steps accumulate between tissue samples', (
    tester,
  ) async {
    await setSize(tester, const Size(1400, 900));
    await tester.pumpWidget(harness());
    ProviderScope.containerOf(tester.element(find.byType(PlanCanvasPage)))
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 9, bottomTimeMinutes: 2);
    await tester.pumpAndSettle();
    final slider = find.descendant(
      of: find.byType(PlanTissueReadout),
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    Slider control() => tester.widget<Slider>(slider);
    final start = control().value;
    final spoken = control().semanticFormatterCallback!;
    tester.semantics.performAction(
      find.semantics.byValue(spoken(start)),
      SemanticsAction.focus,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(control().value, lessThan(start));
    expect(spoken(control().value), spoken(start));
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
    }
    expect(spoken(control().value), isNot(spoken(start)));
  });

  for (final phone in [true, false]) {
    testWidgets(
      'Tissue loading follows gas and chart on ${phone ? "phone" : "desktop"}',
      (tester) async {
        await setSize(
          tester,
          phone ? const Size(390, 844) : const Size(1400, 900),
        );
        await tester.pumpWidget(harness());
        seed(tester);
        await tester.pumpAndSettle();
        if (phone) {
          await tester.tap(find.text('Results'));
          await tester.pumpAndSettle();
        }
        final chart = find.byKey(const Key('planChartOverlay'));
        final section = find.byType(PlanTissueReadout);
        final bars = find.byType(TissuePressureBarChart);
        expect(
          tester.getTopLeft(section).dy,
          greaterThan(tester.getBottomLeft(find.byType(PlanGasRow).last).dy),
        );
        void expectVisible() {
          final visible = tester
              .getRect(find.byType(PlanCanvasPage))
              .intersect(
                tester.getRect(
                  find.byWidget(Scrollable.of(tester.element(bars)).widget),
                ),
              );
          final rect = tester.getRect(bars);
          expect(visible.intersect(rect), rect);
        }

        if (!phone) {
          await tester.drag(
            find.byType(PlanGasRow).first,
            const Offset(0, -320),
          );
          await tester.pumpAndSettle();
          expectVisible();
        }
        final scope = ProviderScope.containerOf(tester.element(chart));
        final rect = tester.getRect(chart);
        final point =
            rect.topLeft + Offset(rect.width * .77, rect.height * .53);
        final gesture = await tester.createGesture(
          kind: phone ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
        );
        if (phone) {
          await gesture.down(
            rect.topLeft + Offset(rect.width * .45, rect.height * .53),
          );
        } else {
          await gesture.addPointer(location: Offset.zero);
        }
        await gesture.moveTo(point);
        await tester.pump();
        final status = tester.widget<TissuePressureBarChart>(bars).status;
        expect(scope.read(scrubTimeProvider), greaterThan(1200));
        expect(status.currentDepthMeters, inExclusiveRange(0, 30));
        final reading = find.descendant(
          of: section,
          matching: find.textContaining(RegExp(r'23:\d\d at 5\.5m')),
        );
        expect(phone ? reading : reading.hitTestable(), findsOneWidget);
        if (phone) {
          await gesture.up();
        } else {
          await gesture.moveTo(Offset.zero);
          await gesture.removePointer();
        }
        await tester.pumpAndSettle();
        expect(scope.read(scrubTimeProvider), isNull);
        expect(
          tester.widget<TissuePressureBarChart>(bars).status.currentDepthMeters,
          30,
        );
        if (!phone) {
          final slider = find.descendant(
            of: section,
            matching: find.byType(Slider),
          );
          await tester.ensureVisible(slider);
          await tester.pumpAndSettle();
          final bottom = find.semantics.byValue('20:00 at 30.0m');
          expect(bottom, findsOneWidget);
          tester.semantics.performAction(bottom, SemanticsAction.focus);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          final afterKey = tester.widget<Slider>(slider).value;
          expect(afterKey, greaterThan(1200));
          final control = tester.widget<Slider>(slider);
          final spoken = control.semanticFormatterCallback!;
          tester.semantics.increase(find.semantics.byValue(spoken(afterKey)));
          await tester.pumpAndSettle();
          expect(tester.widget<Slider>(slider).value, greaterThan(afterKey));
          expect(
            find.semantics.byValue(spoken(tester.widget<Slider>(slider).value)),
            findsOneWidget,
          );
          expect(
            tester
                .widget<TissuePressureBarChart>(bars)
                .status
                .currentDepthMeters,
            lessThan(30),
          );
          await tester.tap(find.byTooltip('Bottom Time'));
          await tester.pumpAndSettle();
          expect(bottom, findsOneWidget);
        }
        if (phone) {
          await tester.drag(find.text('Results'), const Offset(0, -600));
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(
            tester.element(section),
            alignment: .5,
          );
          await tester.pumpAndSettle();
          final slider = find.descendant(
            of: section,
            matching: find.byType(Slider),
          );
          expect(slider.hitTestable(), findsOneWidget);
          final control = tester.widget<Slider>(slider);
          expect(
            control.semanticFormatterCallback!(control.value),
            '20:00 at 30.0m',
          );
          final track = tester.getRect(slider);
          final drag = await tester.startGesture(track.center);
          await drag.moveTo(track.centerRight - const Offset(58, 0));
          await tester.pump();
          expectVisible();
          final selected = tester.widget<TissuePressureBarChart>(bars).status;
          expect(selected.currentDepthMeters, inExclusiveRange(0, 30));
          expect(
            find
                .textContaining(
                  'at ${selected.currentDepthMeters.toStringAsFixed(1)}m',
                )
                .hitTestable(),
            findsOneWidget,
          );
          await drag.up();
          await tester.pumpAndSettle();
          expect(tester.widget<TissuePressureBarChart>(bars).status, selected);
          await tester.tap(find.byTooltip('Bottom Time'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TissuePressureBarChart>(bars)
                .status
                .currentDepthMeters,
            30,
          );
        }
      },
    );
  }
}
