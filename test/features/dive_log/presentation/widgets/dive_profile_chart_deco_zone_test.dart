import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Issue #5275: the deco zone line and its entry marker.
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier(super.settings);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _profile = [
  for (var i = 0; i < 20; i++)
    DiveProfilePoint(
      timestamp: i * 60,
      depth: i < 3 ? i * 13.0 : (i < 14 ? 39.0 : (19 - i) * 7.0),
    ),
];

/// Above the surface for two samples, then down to 30 m and back to 12 m.
final _zone = [
  for (var i = 0; i < 20; i++)
    i < 2 ? -2.0 : (i < 14 ? i * 2.0 + 4 : 30.0 - (i - 14) * 3),
];

const DecoZoneEntry _entry = (seconds: 850, depthMeters: 29);

Widget _harness({
  AppSettings settings = const AppSettings(defaultShowDecoZone: true),
  List<double>? zone,
  DecoZoneEntry? entry = _entry,
  double width = 600,
  Color? cardColor,
  void Function(List<TooltipRow>? rows)? onTooltipData,
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWith((ref) => _TestSettingsNotifier(settings)),
  ],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: 360,
        child: Card(
          color: cardColor,
          margin: EdgeInsets.zero,
          child: DiveProfileChart(
            profile: _profile,
            maxDepth: 39,
            decoZoneCurve: zone,
            decoZoneEntry: entry,
            tooltipPresentation: TooltipPresentation.external,
            onTooltipData: onTooltipData,
          ),
        ),
      ),
    ),
  ),
);

final _dot = find.byKey(const ValueKey('decoZoneEntryDot'));

Iterable<LineChartBarData> _zoneBars(WidgetTester tester) => tester
    .widget<LineChart>(find.byType(LineChart))
    .data
    .lineBarsData
    .where((b) => b.color == ProfileMetricColors.decoZone);

Future<void> _rowsAt(WidgetTester tester, double fraction) async {
  final rect = tester.getRect(find.byType(LineChart));
  final gesture = await tester.startGesture(
    Offset(rect.left + rect.width * fraction, rect.center.dy),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(2, 0));
  await tester.pump();
  addTearDown(() async => gesture.up());
}

/// The dot is where the chart's own axes put 850 s and 29 m.
void _expectDotOnChart(WidgetTester tester, {required double unitsPerMeter}) {
  final data = tester.widget<LineChart>(find.byType(LineChart)).data;
  final chart = tester.getRect(find.byType(LineChart));
  final titles = data.titlesData;
  double reserved(AxisTitles axis) =>
      (axis.sideTitles.showTitles ? axis.sideTitles.reservedSize : 0) +
      (axis.axisNameWidget == null ? 0 : axis.axisNameSize);
  final plot = Rect.fromLTRB(
    chart.left + reserved(titles.leftTitles),
    chart.top + reserved(titles.topTitles),
    chart.right - reserved(titles.rightTitles),
    chart.bottom - reserved(titles.bottomTitles),
  );
  final x =
      plot.left + (850 - data.minX) / (data.maxX - data.minX) * plot.width;
  final y =
      plot.top +
      (data.maxY + 29 * unitsPerMeter) / (data.maxY - data.minY) * plot.height;
  final dot = tester.getCenter(_dot);
  expect(dot.dx, closeTo(x, 1.5));
  expect(dot.dy, closeTo(y, 1.5));
}

void main() {
  testWidgets('draws the line when on, never above the surface', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(zone: _zone));
    await tester.pumpAndSettle();

    final line = _zoneBars(tester).single;
    expect(line.dashArray, isNull);
    final spots = line.spots.where((s) => s != FlSpot.nullSpot).toList();
    expect(spots.every((s) => s.y <= 0), isTrue);
    expect(spots.firstWhere((s) => s.x == 600).y, closeTo(-24, 1e-6));
    expect(_dot, findsOneWidget);
    // Level with the line where the curve passes 29 m, 850 s into 1140 s.
    _expectDotOnChart(tester, unitsPerMeter: 1);
    // The line and its dot carry no text on the graph.
    expect(find.textContaining('29m'), findsNothing);
    expect(find.text('Deco zone'), findsWidgets);
  });

  testWidgets("follows the diver's depth unit", (tester) async {
    await tester.pumpWidget(
      _harness(
        zone: _zone,
        settings: const AppSettings(
          defaultShowDecoZone: true,
          depthUnit: DepthUnit.feet,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = _zoneBars(tester).single;
    expect(
      line.spots.firstWhere((s) => s.x == 600).y,
      closeTo(-24 * 3.28084, 0.01),
    );
    _expectDotOnChart(tester, unitsPerMeter: 3.28084);
    expect(find.textContaining('95ft'), findsNothing);
  });

  testWidgets('draws nothing while off', (tester) async {
    await tester.pumpWidget(
      _harness(zone: _zone, settings: const AppSettings()),
    );
    await tester.pumpAndSettle();

    expect(_zoneBars(tester), isEmpty);
    expect(_dot, findsNothing);
    expect(find.text('Deco zone'), findsNothing);
  });

  for (final (name, zone) in [('empty', const <double>[]), ('missing', null)]) {
    testWidgets('an $name curve offers nothing', (tester) async {
      List<TooltipRow>? rows;
      await tester.pumpWidget(
        _harness(zone: zone, entry: null, onTooltipData: (r) => rows = r),
      );
      await tester.pumpAndSettle();
      await _rowsAt(tester, 0.5);

      expect(_zoneBars(tester), isEmpty);
      expect(find.textContaining('Deco zone'), findsNothing);
      expect(rows!.where((r) => r.label == 'Deco zone'), isEmpty);
    });
  }

  testWidgets('a curve without an entry draws the line alone', (tester) async {
    await tester.pumpWidget(_harness(zone: _zone, entry: null));
    await tester.pumpAndSettle();

    expect(_zoneBars(tester), hasLength(1));
    expect(_dot, findsNothing);
  });

  testWidgets('the readout gives the depth, or a dash above the surface', (
    tester,
  ) async {
    List<TooltipRow>? rows;
    await tester.pumpWidget(
      _harness(zone: _zone, onTooltipData: (r) => rows = r),
    );
    await tester.pumpAndSettle();
    await _rowsAt(tester, 0.6);
    expect(
      rows!.singleWhere((r) => r.label == 'Deco zone').value,
      matches(RegExp(r'^\d+(\.\d)?m$')),
    );
  });

  testWidgets('the readout shows a dash while the zone is above the surface', (
    tester,
  ) async {
    List<TooltipRow>? rows;
    await tester.pumpWidget(
      _harness(
        zone: List.filled(20, -1),
        entry: null,
        onTooltipData: (r) => rows = r,
      ),
    );
    await tester.pumpAndSettle();
    await _rowsAt(tester, 0.6);
    expect(rows!.singleWhere((r) => r.label == 'Deco zone').value, '-');
  });

  for (final seconds in [10.0, 1130.0]) {
    testWidgets('the dot stays on the chart at ${seconds}s on a phone', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          zone: _zone,
          width: 320,
          entry: (seconds: seconds, depthMeters: 3),
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.getRect(find.byType(LineChart));
      final dot = tester.getRect(_dot);
      expect(chart.contains(dot.center), isTrue);
    });
  }

  testWidgets("the dot's ring is the colour of the card behind it", (
    tester,
  ) async {
    const card = Color(0xFF334455);
    await tester.pumpWidget(_harness(zone: _zone, cardColor: card));
    await tester.pumpAndSettle();

    final decoration =
        tester.widget<Container>(_dot).decoration! as BoxDecoration;
    expect((decoration.border! as Border).top.color, card);
  });
}
