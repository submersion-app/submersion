import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The forecast's figures in the diver's language and units. Each gives null
/// for a value the source left out, so the caller can drop the line.
class ForecastText {
  const ForecastText(this.l10n, this.units);

  final AppLocalizations l10n;
  final UnitFormatter units;

  /// [celsius] in the diver's unit, without the unit. Whole degrees: a
  /// forecast is no more exact than that.
  String degrees(double celsius) {
    final rounded = units.convertTemperature(celsius).roundToDouble();
    // Just below zero rounds to -0.0, which would keep its minus sign.
    return formatFixedForDisplay(rounded == 0 ? 0.0 : rounded, 0);
  }

  String? temperature(double? celsius) =>
      celsius == null ? null : '${degrees(celsius)}${units.temperatureSymbol}';

  String? high(double? celsius) => switch (temperature(celsius)) {
    final figure? => l10n.siteWeather_high(figure),
    null => null,
  };

  String? low(double? celsius) => switch (temperature(celsius)) {
    final figure? => l10n.siteWeather_low(figure),
    null => null,
  };

  String? wind(double? speed, [double? direction]) {
    if (speed == null) return null;
    final figure = units.formatWindSpeed(speed);
    return direction == null
        ? l10n.siteWeather_wind(figure)
        : l10n.siteWeather_windFrom(figure, _compass(direction));
  }

  String? gusts(double? speed) => speed == null
      ? null
      : l10n.siteWeather_gusts(units.formatWindSpeed(speed));

  String? waves(double? height, [double? period]) {
    if (height == null) return null;
    final figure = units.formatDepth(height);
    return period == null
        ? l10n.siteWeather_waves(figure)
        : l10n.siteWeather_wavesPeriod(figure, '${period.round()}');
  }

  String? sea(double? celsius) => switch (temperature(celsius)) {
    final figure? => l10n.siteWeather_seaTemp(figure),
    null => null,
  };

  String? rain(double? percent) => percent == null
      ? null
      : l10n.siteWeather_rainChance('${percent.round()}');

  /// The nearest of the eight points to [degrees].
  String _compass(double degrees) => switch ((degrees / 45).round() % 8) {
    0 => l10n.siteWeather_dir_n,
    1 => l10n.siteWeather_dir_ne,
    2 => l10n.siteWeather_dir_e,
    3 => l10n.siteWeather_dir_se,
    4 => l10n.siteWeather_dir_s,
    5 => l10n.siteWeather_dir_sw,
    6 => l10n.siteWeather_dir_w,
    _ => l10n.siteWeather_dir_nw,
  };
}
