import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';
import 'package:submersion/features/weather/presentation/widgets/weather_description_builder.dart';

/// The conditions at the site at this moment.
///
/// The sky is a word with no icon beside it: nothing here knows when the sun
/// sets at the site, and a clear night must not show a sun.
class ForecastNowRow extends StatelessWidget {
  const ForecastNowRow({super.key, required this.forecast, required this.text});

  final SiteForecast forecast;
  final ForecastText text;

  @override
  Widget build(BuildContext context) {
    final now = forecast.now;
    final sea = forecast.seaNow;
    if (now == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final temperature = text.temperature(now.airTemp);
    final sky = wmoCodeLabel(text.l10n, now.weatherCode);

    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: Spacing.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(text.l10n.siteWeather_now, style: muted),
              if (temperature != null)
                Text(temperature, style: theme.textTheme.titleLarge),
              if (sky != null) Text(sky, style: theme.textTheme.bodyMedium),
            ],
          ),
          const SizedBox(height: Spacing.s4),
          Wrap(
            spacing: Spacing.s16,
            runSpacing: Spacing.s2,
            children: [
              for (final line in [
                text.wind(now.windSpeed, now.windDirection),
                text.gusts(now.windGust),
                text.waves(sea?.waveHeight, sea?.wavePeriod),
                text.sea(sea?.waterTemp),
              ].nonNulls)
                Text(line, style: theme.textTheme.bodyMedium),
            ],
          ),
        ],
      ),
    );
  }
}
