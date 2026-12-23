import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/site_time_zone.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/domain/services/forecast_summary.dart';
import 'package:submersion/features/weather/presentation/providers/site_forecast_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_day_parts.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_day_strip.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_now_row.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Present weather and a five-day forecast for a dive site.
///
/// Gives figures only. Whether they make a dive is the diver's call, so
/// nothing here rates a day or colours one good or bad.
class SiteWeatherSection extends ConsumerWidget {
  const SiteWeatherSection({
    super.key,
    required this.location,
    this.waterType,
    this.enclosed = false,
  });

  final GeoPoint location;

  /// Tells the site's own water from a sea nearby; null when not known.
  final WaterType? waterType;

  /// Whether the site is cut off from a sea or lake beside it, as a quarry is,
  /// so the waves there are not its own.
  final bool enclosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = (
      location: location,
      waterType: waterType,
      enclosed: enclosed,
    );
    final state = ref.watch(siteForecastProvider(place));
    final snapshot = state.value;
    final weather = snapshot?.weather;
    final forecast = weather == null
        ? null
        : summarizeForecast(
            weather: weather.series,
            sea: snapshot?.sea?.series,
            waterType: waterType,
            enclosed: enclosed,
            now: clock.now(),
            siteClock: SiteTimeZone.wallClockConverterFor(
              location.latitude,
              location.longitude,
            ),
          );

    if (snapshot != null && forecast != null && forecast.days.isNotEmpty) {
      return _Forecast(
        // A new place starts over, on its first day.
        key: ValueKey(location),
        forecast: forecast,
        snapshot: snapshot,
      );
    }
    final waiting =
        !state.hasError && (snapshot == null || snapshot.refreshing);
    return _WeatherCard(
      children: [
        if (waiting)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(Spacing.s16),
              child: CircularProgressIndicator(),
            ),
          )
        else
          Wrap(
            spacing: Spacing.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(context.l10n.siteWeather_unavailable),
              TextButton(
                onPressed: () => ref.invalidate(siteForecastProvider(place)),
                child: Text(context.l10n.common_action_retry),
              ),
            ],
          ),
      ],
    );
  }
}

class _Forecast extends ConsumerStatefulWidget {
  const _Forecast({super.key, required this.forecast, required this.snapshot});

  final SiteForecast forecast;
  final SiteForecastSnapshot snapshot;

  @override
  ConsumerState<_Forecast> createState() => _ForecastState();
}

class _ForecastState extends ConsumerState<_Forecast> {
  /// The date the diver picked, held as a date so it stays the same day when
  /// the strip moves on. One no longer in the strip gives way to the first.
  DateTime? _picked;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final text = ForecastText(l10n, units);
    final forecast = widget.forecast;
    final snapshot = widget.snapshot;
    final selected = forecast.days.firstWhere(
      (day) => day.date == _picked,
      orElse: () => forecast.days.first,
    );
    final hasWaves =
        forecast.seaNow?.waveHeight != null ||
        forecast.days.any((day) => day.waveHeight != null);
    final showsSea = hasWaves || forecast.seaNow != null;

    return _WeatherCard(
      updated: l10n.siteWeather_updated(_fetchedAt(showsSea: showsSea)),
      children: [
        if (snapshot.weatherFailed || (snapshot.seaFailed && showsSea))
          _Note(
            icon: Icons.sync_problem,
            text: l10n.siteWeather_couldNotUpdate,
          ),
        if (snapshot.seaFailed && !showsSea && !forecast.noSeaHere)
          _Note(icon: Icons.waves, text: l10n.siteWeather_wavesUnavailable),
        ForecastNowRow(forecast: forecast, text: text),
        ForecastDayStrip(
          forecast: forecast,
          selected: selected,
          hasWaves: hasWaves,
          text: text,
          onSelected: (day) => setState(() => _picked = day.date),
        ),
        ForecastDayParts(day: selected, text: text),
        _Footer(hasWaves: hasWaves),
      ],
    );
  }

  /// When the oldest figures on show were fetched, on the device's clock,
  /// with the weekday when that was not today.
  String _fetchedAt({required bool showsSea}) {
    final weather = widget.snapshot.weather!.fetchedAt;
    final sea = showsSea ? widget.snapshot.sea?.fetchedAt : null;
    final oldest = sea != null && sea.isBefore(weather) ? sea : weather;
    final local = oldest.toLocal();
    final time = ref.watch(unitFormatterProvider).formatTime(local);
    return DateUtils.isSameDay(local, clock.now().toLocal())
        ? time
        : '${DateFormat.E(context.l10n.localeName).format(local)} $time';
  }
}

/// The card's frame and heading.
class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.children, this.updated});

  final List<Widget> children;
  final String? updated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final updated = this.updated;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Spacing.s12,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Spacing.s8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: Spacing.s8,
                  children: [
                    Icon(
                      Icons.wb_sunny_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    Flexible(
                      child: Text(
                        context.l10n.siteWeather_title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                if (updated != null)
                  Text(
                    updated,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      spacing: Spacing.s8,
      children: [
        Icon(icon, size: 16, color: muted),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      ],
    );
  }
}

/// What the figures are, and whose. Open-Meteo asks for the credit to link to
/// its site.
class _Footer extends StatelessWidget {
  const _Footer({required this.hasWaves});

  final bool hasWaves;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return Wrap(
      spacing: Spacing.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasWaves)
          Text(
            l10n.siteWeather_offshoreEstimate,
            style: small?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        Semantics(
          link: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.r4),
            onTap: () => launchUrl(
              Uri.parse('https://open-meteo.com/'),
              mode: LaunchMode.externalApplication,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: kMinInteractiveDimension,
              ),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  l10n.siteWeather_credit,
                  style: small?.copyWith(color: theme.colorScheme.primary),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
