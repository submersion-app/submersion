import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Scroll-to-zoom works only inside the plot (issue #5478): a wheel or
/// two-finger trackpad scroll over an axis leaves the zoom alone, and the
/// trackpad scroll goes to the page instead.

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A 50-minute dive, 5 s samples, down to 30 m.
List<DiveProfilePoint> _profile() => List.generate(600, (i) {
  final phase = i / 600.0;
  return DiveProfilePoint(
    timestamp: i * 5,
    depth: 30 * (phase < 0.5 ? phase * 2 : (1 - phase) * 2),
  );
});

/// The chart at the top of a scrolling page, as on dive details.
Widget _page(ScrollController page) => ProviderScope(
  overrides: [settingsProvider.overrideWith((ref) => _TestSettingsNotifier())],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        controller: page,
        child: Column(
          children: [
            SizedBox(
              width: 800,
              height: 500,
              child: DiveProfileChart(profile: _profile()),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    ),
  ),
);

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart).first).data;

double _timeSpan(WidgetTester tester) =>
    _data(tester).maxX - _data(tester).minX;

Rect _chartRect(WidgetTester tester) =>
    tester.getRect(find.byType(LineChart).first);

/// Over the depth axis labels, left of the plot.
Offset _leftAxis(WidgetTester tester) {
  final r = _chartRect(tester);
  return Offset(r.left + 12, r.center.dy);
}

/// Over the time axis labels, below the plot.
Offset _bottomAxis(WidgetTester tester) {
  final r = _chartRect(tester);
  return Offset(r.center.dx, r.bottom - 8);
}

Future<void> _wheelIn(WidgetTester tester, Offset at, {int clicks = 4}) async {
  for (var i = 0; i < clicks; i++) {
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, -100)),
    );
    await tester.pump();
  }
}

/// A two-finger scroll: fingers moving down ([down] true) zoom the chart in,
/// fingers moving up scroll the page down.
Future<void> _trackpadScroll(
  WidgetTester tester,
  Offset at, {
  required bool down,
}) async {
  final step = down ? 40.0 : -40.0;
  final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await pad.panZoomStart(at);
  for (var i = 1; i <= 4; i++) {
    await pad.panZoomUpdate(at, pan: Offset(0, step * i));
    await tester.pump();
  }
  await pad.panZoomEnd();
  await tester.pumpAndSettle();
}

void _ignoreOverflowErrors() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.toString().contains('overflowed')) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

void main() {
  late ScrollController page;

  setUp(() => page = ScrollController());
  tearDown(() => page.dispose());

  Future<double> pumpChart(WidgetTester tester) async {
    _ignoreOverflowErrors();
    await tester.pumpWidget(_page(page));
    await tester.pumpAndSettle();
    return _timeSpan(tester);
  }

  group('mouse wheel', () {
    testWidgets('zooms over the plot', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), lessThan(fullSpan));
    });

    testWidgets('does not zoom over the depth axis', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _leftAxis(tester));

      expect(_timeSpan(tester), fullSpan);
    });

    testWidgets('does not zoom over the time axis', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _bottomAxis(tester));

      expect(_timeSpan(tester), fullSpan);
    });
  });

  group('trackpad scroll', () {
    testWidgets('zooms over the plot without scrolling the page', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);

      await _trackpadScroll(tester, _chartRect(tester).center, down: true);

      expect(_timeSpan(tester), lessThan(fullSpan));
      expect(page.offset, 0);
    });

    testWidgets('over the depth axis scrolls the page and does not zoom', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);

      await _trackpadScroll(tester, _leftAxis(tester), down: true);
      expect(_timeSpan(tester), fullSpan);

      await _trackpadScroll(tester, _leftAxis(tester), down: false);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('over the time axis scrolls the page and does not zoom', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);

      await _trackpadScroll(tester, _bottomAxis(tester), down: true);
      expect(_timeSpan(tester), fullSpan);

      await _trackpadScroll(tester, _bottomAxis(tester), down: false);
      expect(page.offset, greaterThan(0));
    });
  });
}
