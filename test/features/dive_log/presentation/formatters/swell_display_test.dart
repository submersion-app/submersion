import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/formatters/swell_display.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Swell as the diver reads it (issue #5197).
void main() {
  const metric = UnitFormatter(AppSettings(depthUnit: DepthUnit.meters));
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));
  late AppLocalizations en;

  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
  });

  Dive dive({double? height, double? min, double? max}) => Dive(
    id: 'd',
    dateTime: DateTime.utc(2026, 1, 1),
    swellHeight: height,
    swellMinMeters: min,
    swellMaxMeters: max,
  );

  String? show(Dive d, [UnitFormatter units = metric]) =>
      formatDiveSwell(dive: d, l10n: en, units: units);

  test('band names', () {
    expect(swellBandName(SwellBand.none, en), 'None');
    expect(swellBandName(SwellBand.small, en), 'Small');
    expect(swellBandName(SwellBand.medium, en), 'Medium');
    expect(swellBandName(SwellBand.high, en), 'High');
  });

  test('a height shows with its band', () {
    expect(show(dive(height: 0.8)), '0.8m · Medium');
  });

  test('a height is banded as shown, in feet too', () {
    expect(show(dive(height: 1.2497), imperial), '4.1ft · High');
  });

  test('a band range shows with its band', () {
    expect(show(dive(min: 0.5, max: 1.25)), '0.5-1.25 m · Medium');
    expect(show(dive(max: 0.1)), 'under 0.1 m · None');
    expect(show(dive(min: 1.25)), '1.25 m+ · High');
  });

  test('a range in feet converts at one decimal', () {
    expect(show(dive(min: 0.5, max: 1.25), imperial), '1.6-4.1 ft · Medium');
  });

  test('a range crossing an edge shows without a band', () {
    expect(show(dive(min: 0.3, max: 0.8)), '0.3-0.8 m');
  });

  test('no swell is null', () {
    expect(show(dive()), isNull);
  });

  test('a height wins over a range', () {
    expect(show(dive(height: 0.3, min: 0.5, max: 1.25)), '0.3m · Small');
  });

  test('formatSwellRange alone', () {
    expect(
      formatSwellRange(const MetreRange(minM: 0.1, maxM: 0.5), en, metric),
      '0.1-0.5 m',
    );
  });
}
