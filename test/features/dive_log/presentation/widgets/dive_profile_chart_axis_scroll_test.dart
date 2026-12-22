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

/// A 50-minute dive, 5 s samples, down to 30 m. With [temperature] the
/// chart shows its right-hand temperature axis (the default right metric).
List<DiveProfilePoint> _profile({bool temperature = false}) =>
    List.generate(600, (i) {
      final phase = i / 600.0;
      return DiveProfilePoint(
        timestamp: i * 5,
        depth: 30 * (phase < 0.5 ? phase * 2 : (1 - phase) * 2),
        temperature: temperature ? 24 - 4 * phase : null,
      );
    });

/// The chart at the top of a scrolling page, as on dive details.
Widget _page(ScrollController page, {bool temperature = false}) =>
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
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
                  child: DiveProfileChart(
                    profile: _profile(temperature: temperature),
                  ),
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

/// Over the right-hand metric axis labels, right of the plot.
Offset _rightAxis(WidgetTester tester) {
  final r = _chartRect(tester);
  return Offset(r.right - 12, r.center.dy);
}

/// Over the time axis labels, below the plot.
Offset _bottomAxis(WidgetTester tester) {
  final r = _chartRect(tester);
  return Offset(r.center.dx, r.bottom - 8);
}

/// A wheel scroll down, which scrolls the page when the chart leaves it.
Future<void> _wheelDown(WidgetTester tester, Offset at) async {
  await tester.sendEventToBinding(
    PointerScrollEvent(position: at, scrollDelta: const Offset(0, 100)),
  );
  await tester.pump();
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

  Future<double> pumpChart(
    WidgetTester tester, {
    bool temperature = false,
  }) async {
    _ignoreOverflowErrors();
    await tester.pumpWidget(_page(page, temperature: temperature));
    await tester.pumpAndSettle();
    return _timeSpan(tester);
  }

  group('mouse wheel', () {
    testWidgets('zooms over the plot', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), lessThan(fullSpan));
    });

    testWidgets('over the plot zooms without also scrolling the page', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);
      page.jumpTo(100);
      await tester.pump();

      // A wheel up would scroll the page back to the top if the chart left
      // it to the page.
      await _wheelIn(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), lessThan(fullSpan));
      expect(page.offset, 100);
    });

    testWidgets('down over an unzoomed plot scrolls the page: there is '
        'nothing to zoom out', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _wheelDown(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), fullSpan);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('down over a zoomed plot zooms out without scrolling', (
      tester,
    ) async {
      await pumpChart(tester);
      await _wheelIn(tester, _chartRect(tester).center);
      final zoomedSpan = _timeSpan(tester);

      await _wheelDown(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), greaterThan(zoomedSpan));
      expect(page.offset, 0);
    });

    testWidgets('does not zoom over the depth axis, and scrolls the page', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _leftAxis(tester));
      expect(_timeSpan(tester), fullSpan);

      await _wheelDown(tester, _leftAxis(tester));
      expect(page.offset, greaterThan(0));
    });

    testWidgets('does not zoom over the time axis, and scrolls the page', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester);

      await _wheelIn(tester, _bottomAxis(tester));
      expect(_timeSpan(tester), fullSpan);

      await _wheelDown(tester, _bottomAxis(tester));
      expect(page.offset, greaterThan(0));
    });
  });

  group('right-hand metric axis', () {
    testWidgets('the wheel does not zoom over it', (tester) async {
      final fullSpan = await pumpChart(tester, temperature: true);

      await _wheelIn(tester, _rightAxis(tester));

      expect(_timeSpan(tester), fullSpan);
    });

    testWidgets('a trackpad scroll over it scrolls the page, not the zoom', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester, temperature: true);

      await _trackpadScroll(tester, _rightAxis(tester), down: true);
      expect(_timeSpan(tester), fullSpan);

      await _trackpadScroll(tester, _rightAxis(tester), down: false);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('the plot still zooms with the right axis shown', (
      tester,
    ) async {
      final fullSpan = await pumpChart(tester, temperature: true);

      await _wheelIn(tester, _chartRect(tester).center);

      expect(_timeSpan(tester), lessThan(fullSpan));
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

    testWidgets('fingers up over an unzoomed plot scroll the page: there is '
        'nothing to zoom out', (tester) async {
      final fullSpan = await pumpChart(tester);

      await _trackpadScroll(tester, _chartRect(tester).center, down: false);

      expect(_timeSpan(tester), fullSpan);
      expect(page.offset, greaterThan(0));
    });

    testWidgets('fingers up over a zoomed plot zoom out without scrolling', (
      tester,
    ) async {
      await pumpChart(tester);
      await _wheelIn(tester, _chartRect(tester).center);
      final zoomedSpan = _timeSpan(tester);

      await _trackpadScroll(tester, _chartRect(tester).center, down: false);

      expect(_timeSpan(tester), greaterThan(zoomedSpan));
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
