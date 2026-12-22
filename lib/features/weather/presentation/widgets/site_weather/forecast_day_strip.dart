import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/weather_code_icon.dart';
import 'package:submersion/features/weather/presentation/widgets/weather_description_builder.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Narrowest a day may get before the strip scrolls sideways instead, at the
/// normal text size. Off the spacing scale: it is what "126 km/h" needs.
const double _minDayWidth = 60;

/// The days ahead side by side, with one of them selected.
class ForecastDayStrip extends StatelessWidget {
  const ForecastDayStrip({
    super.key,
    required this.forecast,
    required this.selected,
    required this.hasWaves,
    required this.text,
    required this.onSelected,
  });

  final SiteForecast forecast;
  final ForecastDay selected;

  /// Whether any day has waves, which gives every day the line, so the days
  /// stay lined up.
  final bool hasWaves;
  final ForecastText text;
  final ValueChanged<ForecastDay> onSelected;

  @override
  Widget build(BuildContext context) {
    final minWidth = MediaQuery.textScalerOf(context).scale(_minDayWidth);
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = forecast.days.length;
        final gaps = Spacing.s4 * (count - 1);
        final share = (constraints.maxWidth - gaps) / count;
        // Drag by mouse as well as touch: a horizontal scroll view takes no
        // mouse drag by default, and the last days could not be reached.
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(
            context,
          ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Spacing.s4,
                children: [
                  for (final day in forecast.days)
                    SizedBox(
                      width: math.max(share, minWidth),
                      child: _DayTile(
                        day: day,
                        isToday: _isSameDay(day.date, forecast.siteNow),
                        selected: day.date == selected.date,
                        hasWaves: hasWaves,
                        text: text,
                        onTap: () => onSelected(day),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _DayTile extends StatelessWidget {
  _DayTile({
    required this.day,
    required this.isToday,
    required this.selected,
    required this.hasWaves,
    required this.text,
    required this.onTap,
  }) : super(
         key: ValueKey(
           'siteWeatherDay-${DateFormat('yyyy-MM-dd', 'en').format(day.date)}',
         ),
       );

  final ForecastDay day;
  final bool isToday;
  final bool selected;
  final bool hasWaves;
  final ForecastText text;
  final VoidCallback onTap;

  AppLocalizations get _l10n => text.l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    final figures = theme.textTheme.bodySmall?.copyWith(color: ink);

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: _spoken(context),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.r8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: Spacing.s8,
              horizontal: Spacing.s2,
            ),
            child: Column(
              spacing: Spacing.s4,
              children: [
                _line(
                  isToday
                      ? _l10n.tides_label_today
                      : DateFormat.E(_l10n.localeName).format(day.date),
                  theme.textTheme.labelLarge?.copyWith(color: ink),
                ),
                Icon(weatherCodeIcon(day.weatherCode), color: ink),
                _line('${_degrees(day.high)} / ${_degrees(day.low)}', figures),
                _line(text.units.formatWindSpeed(day.windSpeed), figures),
                if (hasWaves)
                  _line(text.units.formatDepth(day.waveHeight), figures),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One line, made smaller rather than broken where a figure is too long:
  /// "126 km/h" over two lines reads as two values.
  Widget _line(String value, TextStyle? style) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(value, style: style, maxLines: 1),
  );

  /// Whole degrees without the unit, which the line above the strip gives.
  String _degrees(double? celsius) =>
      celsius == null ? '--' : '${text.degrees(celsius)}°';

  /// The tile as one sentence: its bare figures mean nothing without the
  /// column's shape.
  String _spoken(BuildContext context) => [
    if (isToday) _l10n.tides_label_today,
    DateFormat.EEEE(_l10n.localeName).format(day.date),
    wmoCodeLabel(_l10n, day.weatherCode),
    text.temperature(day.high),
    text.temperature(day.low),
    text.wind(day.windSpeed),
    text.waves(day.waveHeight),
  ].nonNulls.join(', ');
}
