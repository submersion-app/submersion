import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_stat_line.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_stat_sample_value.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

const _metric = UnitFormatter(AppSettings());

CompactDiveStat _stat(DiveField field, String text) =>
    CompactDiveStat(field: field, text: text, hasValue: text != '--');

const _rmv = 'RMV: 18.8 L/min';

/// Depth and runtime, then RMV and water temperature as optional stats.
Widget _line({
  required double width,
  String depth = '28.8m',
  String runtime = '1h 28m',
  String rmv = '18.8 L/min',
  String temperature = '28C',
  List<String> badges = const ['Rec', 'Night'],
  bool optional = true,
  double textScale = 1,
}) => testApp(
  child: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: CompactDiveStatLine(
          stats: [
            _stat(DiveField.maxDepth, depth),
            _stat(DiveField.runtime, runtime),
          ],
          optionalStats: [
            if (optional) ...[
              _stat(DiveField.rmv, rmv),
              _stat(DiveField.waterTemp, temperature),
            ],
          ],
          diveTypeLabels: badges,
          units: _metric,
          accentColor: Colors.teal,
          dimColor: Colors.grey,
        ),
      ),
    ),
  ),
);

/// How many of the four stats the line shows.
int _count(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(CompactDiveStatLine),
        matching: find.byType(Text),
      ),
    )
    .length;

Future<int> _countAt(
  WidgetTester tester,
  double width, {
  String depth = '28.8m',
  String runtime = '1h 28m',
  String rmv = '18.8 L/min',
  List<String> badges = const [],
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    _line(
      width: width,
      depth: depth,
      runtime: runtime,
      rmv: rmv,
      badges: badges,
      textScale: textScale,
    ),
  );
  expect(tester.takeException(), isNull, reason: 'overflow at $width');
  return _count(tester);
}

/// The narrowest width, in steps of 4, that shows [stats] stats.
Future<double> _widthFor(WidgetTester tester, int stats) async {
  for (var width = 100.0; width <= 1200; width += 4) {
    if (await _countAt(tester, width) >= stats) return width;
  }
  fail('never shows $stats stats');
}

void main() {
  testWidgets('the fourth stat goes first, then the third, never the others', (
    tester,
  ) async {
    var previous = 4;
    final seen = <int>{};
    for (var width = 1200.0; width >= 60; width -= 20) {
      final count = await _countAt(tester, width);
      expect(count, lessThanOrEqualTo(previous));
      seen.add(count);
      previous = count;
    }
    expect(seen, {4, 3, 2});

    await _countAt(tester, await _widthFor(tester, 3));
    expect(find.text(_rmv), findsOneWidget);
    expect(find.text('28C'), findsNothing);
  });

  testWidgets('every row shows the same number, whatever its values', (
    tester,
  ) async {
    for (final stats in [3, 4]) {
      final fits = await _widthFor(tester, stats);
      for (final (width, expected) in [(fits, stats), (fits - 4, stats - 1)]) {
        for (final row in [
          (depth: '6.0m', runtime: '9min', rmv: '--', badges: <String>[]),
          (
            depth: '128.8m',
            runtime: '10h 28m',
            rmv: '128.8 L/min',
            badges: ['Rec', 'Night', 'Wreck', 'Deep'],
          ),
        ]) {
          expect(
            await _countAt(
              tester,
              width,
              depth: row.depth,
              runtime: row.runtime,
              rmv: row.rmv,
              badges: row.badges,
            ),
            // The badges are texts too.
            greaterThanOrEqualTo(expected),
          );
          expect(
            find.textContaining('RMV'),
            expected >= 3 ? findsOneWidget : findsNothing,
          );
          expect(
            find.byIcon(DiveField.waterTemp.icon!),
            expected >= 4 ? findsOneWidget : findsNothing,
          );
        }
      }
    }
  });

  testWidgets('typical values and "+N" fit whole at the tightest width', (
    tester,
  ) async {
    final width = await _widthFor(tester, 4);
    await tester.pumpWidget(_line(width: width));

    for (final text in ['28.8m', '1h 28m', _rmv, '28C']) {
      final size = tester.getSize(find.text(text));
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: tester.widget<Text>(find.text(text)).style,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(size.width, greaterThanOrEqualTo(painter.width), reason: text);
      painter.dispose();
    }
    expect(find.byType(DiveTypeBadge), findsWidgets);
  });

  testWidgets('optional stats never make the line taller', (tester) async {
    Future<double> height({
      required bool optional,
      String temperature = '28C',
    }) async {
      await tester.pumpWidget(
        _line(width: 1200, optional: optional, temperature: temperature),
      );
      return tester.getSize(find.byType(CompactDiveStatLine)).height;
    }

    final plain = await height(optional: false);
    expect(await height(optional: true), plain);
    expect(await height(optional: true, temperature: '山田太郎 ที่นี่ปู่'), plain);
    expect(await height(optional: true, temperature: 'two\nlines'), plain);
  });

  testWidgets('larger text leaves room for fewer stats', (tester) async {
    final width = await _widthFor(tester, 4);
    expect(await _countAt(tester, width, textScale: 2), lessThan(4));
    for (var w = 60.0; w <= 800; w += 60) {
      await _countAt(tester, w, textScale: 2);
    }
  });

  testWidgets('an empty third slot leaves its room to the fourth', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: CompactDiveStatLine(
          stats: [_stat(DiveField.maxDepth, '28.8m')],
          optionalStats: [_stat(DiveField.waterTemp, '28C')],
          diveTypeLabels: const [],
          units: _metric,
          accentColor: Colors.teal,
          dimColor: Colors.grey,
        ),
      ),
    );
    expect(find.text('28C'), findsOneWidget);
  });

  test('a decimal sample is as long as a real value with a fraction', () {
    for (final (field, value) in [
      (DiveField.maxDepth, 32.5),
      (DiveField.waterTemp, 26.3),
      (DiveField.airTemp, 31.4),
      (DiveField.visibility, 12.5),
      (DiveField.startPressure, 203.4),
      (DiveField.altitude, 1234.5),
      (DiveField.gasConsumed, 2412.6),
      (DiveField.totalWeight, 6.5),
      (DiveField.windSpeed, 5.4),
      (DiveField.rmv, 12.7),
      (DiveField.sac, 1.34),
    ]) {
      expect(
        field.formatValue(compactStatSampleValue(field), _metric).length,
        greaterThanOrEqualTo(field.formatValue(value, _metric).length),
        reason: field.name,
      );
    }
  });

  test('every field has a sample its formatter can show', () {
    const imperial = UnitFormatter(
      AppSettings(
        depthUnit: DepthUnit.feet,
        temperatureUnit: TemperatureUnit.fahrenheit,
        pressureUnit: PressureUnit.psi,
        volumeUnit: VolumeUnit.cubicFeet,
        weightUnit: WeightUnit.pounds,
      ),
    );
    for (final field in DiveField.values) {
      for (final units in [_metric, imperial]) {
        final text = field.formatValue(compactStatSampleValue(field), units);
        expect(text, isNot('--'), reason: field.name);
        expect(text, isNotEmpty, reason: field.name);
      }
    }
  });
}
