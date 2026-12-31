import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';

/// Narrowest a part may get before the parts stack instead, at the normal
/// text size. Off the spacing scale: it is what "Wind 126 km/h NW" needs.
const double _minPartWidth = 104;

/// The morning, midday and afternoon of one day.
class ForecastDayParts extends StatelessWidget {
  const ForecastDayParts({super.key, required this.day, required this.text});

  final ForecastDay day;
  final ForecastText text;

  @override
  Widget build(BuildContext context) {
    final minWidth = MediaQuery.textScalerOf(context).scale(_minPartWidth);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measured on all three, so today's columns do not change width as
        // its parts pass.
        final columns = DayPart.values.length;
        final gaps = Spacing.s8 * (columns - 1);
        final share = (constraints.maxWidth - gaps) / columns;
        if (share < minWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Spacing.s12,
            children: [for (final part in day.parts) _part(context, part)],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s8,
          children: [
            for (final part in day.parts)
              SizedBox(width: share, child: _part(context, part)),
          ],
        );
      },
    );
  }

  Widget _part(BuildContext context, ForecastPart part) {
    final theme = Theme.of(context);
    final l10n = text.l10n;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Spacing.s2,
        children: [
          Text(switch (part.part) {
            DayPart.morning => l10n.siteWeather_morning,
            DayPart.midday => l10n.siteWeather_midday,
            DayPart.afternoon => l10n.siteWeather_afternoon,
          }, style: theme.textTheme.labelLarge),
          for (final line in [
            text.wind(part.windSpeed, part.windDirection),
            text.gusts(part.windGust),
            text.waves(part.waveHeight, part.wavePeriod),
            text.rain(part.rainChance),
          ].nonNulls)
            Text(line, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
