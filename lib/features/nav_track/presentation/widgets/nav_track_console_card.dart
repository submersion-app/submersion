import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/bidi_isolate.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/domain/seacraft_enc_console_values.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_console_settings_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Seacraft ENC console's settings and dive plan for a route, read from
/// the console's `.T` file (issue #5921, design spec
/// 2026-12-19-seacraft-enc-plan-and-source-names-design.md). Shows nothing
/// for a route without one (D11).
class NavTrackConsoleCard extends ConsumerWidget {
  const NavTrackConsoleCard({super.key, required this.routeId});

  final String routeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(navTrackConsoleSettingsProvider(routeId)).value;
    if (settings == null) return const SizedBox.shrink();
    return NavTrackConsoleSettingsView(
      settings: settings,
      units: ref.watch(unitFormatterProvider),
    );
  }
}

/// [NavTrackConsoleCard]'s content for [settings], apart from the provider.
class NavTrackConsoleSettingsView extends StatelessWidget {
  const NavTrackConsoleSettingsView({
    super.key,
    required this.settings,
    required this.units,
  });

  final SeacraftEncSettings settings;
  final UnitFormatter units;

  /// The waypoint list scrolls past this height, so a long plan keeps the
  /// page's other cards in reach.
  static const double _maxWaypointListHeight = 320;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final rows = _settingRows(l10n, Directionality.of(context));
    final plan = settings.plan;
    return Card(
      key: const ValueKey('nav-track-console-card'),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: Spacing.s12),
                Expanded(
                  child: Text(
                    l10n.navTrack_console_title,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            for (final (label, value) in rows) _row(theme, label, value),
            if (plan != null) ...[
              const SizedBox(height: Spacing.s16),
              Text(
                l10n.navTrack_console_plan,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: Spacing.s4),
              Text(
                plan.name ?? l10n.navTrack_console_planUnnamed,
                key: const ValueKey('nav-track-console-plan-name'),
                style: theme.textTheme.bodyMedium,
              ),
              if (plan.origin == null) ...[
                const SizedBox(height: Spacing.s4),
                Text(
                  l10n.navTrack_console_planNoOrigin,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (plan.waypoints.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: _maxWaypointListHeight,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: Spacing.s8),
                    itemCount: plan.waypoints.length,
                    itemBuilder: (context, i) =>
                        _waypoint(context, l10n, i + 1, plan.waypoints[i]),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  List<(String, String)> _settingRows(
    AppLocalizations l10n,
    TextDirection direction,
  ) {
    final values = settings.values;
    final rows = <(String, String)>[];
    final loadedAt = settings.planLoadedAt;
    if (loadedAt != null) {
      rows.add((
        l10n.navTrack_console_planLoaded,
        units.formatDateTime(loadedAt.toLocal(), l10n: l10n),
      ));
    }
    if (values['MODE'] case final mode?) {
      rows.add((l10n.navTrack_console_mode, mode));
    }
    if (values['CALIB'] case final calib?) {
      final parsed = parseEncCalibration(calib);
      rows.add((
        l10n.navTrack_console_calibration,
        parsed == null
            ? calib
            : l10n.navTrack_console_calibrationValue(
                parsed.age,
                formatFixedForDisplay(parsed.qualityPercent, 1),
                formatFixedForDisplay(parsed.fieldMicroTesla, 1),
              ),
      ));
    }
    if (values['DECL'] case final decl?) {
      rows.add((l10n.navTrack_console_declination, _degrees(decl, direction)));
    }
    if (values['DEV'] case final dev?) {
      rows.add((l10n.navTrack_console_deviation, _degrees(dev, direction)));
    }
    if (values['LOG'] case final log?) {
      rows.add((
        l10n.navTrack_console_distanceLog,
        switch (parseEncDistanceLog(log)) {
          EncExternalSensorLog(:final pulsesPer100m) =>
            l10n.navTrack_console_logExternal('$pulsesPer100m'),
          EncConstantSpeedLog(:final metresPerMinute) =>
            l10n.navTrack_console_logConstantSpeed(
              units.formatTrackSpeed(metresPerMinute / 60),
            ),
          null => log,
        },
      ));
    }
    if (values['INST.ANGLE'] case final angle?) {
      rows.add((
        l10n.navTrack_console_mountingAngle,
        _degrees(angle, direction),
      ));
    }
    final selected = settings.selectedWaypoint;
    if (selected != null) {
      final name = settings.plan!.waypoints[selected - 1].name;
      rows.add((
        l10n.navTrack_console_selectedTarget,
        name == null ? '$selected' : '$selected. $name',
      ));
    }
    return rows;
  }

  /// [value] in degrees with the sign the console wrote, or as written when
  /// it is not a number. Isolated left to right, so the sign stays in front
  /// of the figure in right-to-left text.
  static String _degrees(String value, TextDirection direction) {
    final degrees = parseEncDegrees(value);
    if (degrees == null) return value;
    final sign = degrees > 0 ? '+' : '';
    return isolateForDirection(
      '$sign${formatFixedForDisplay(degrees, 1)}°',
      direction,
    );
  }

  Widget _row(ThemeData theme, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: Spacing.s8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: Spacing.s12),
        Expanded(
          flex: 3,
          child: Text(value, style: theme.textTheme.bodyMedium),
        ),
      ],
    ),
  );

  Widget _waypoint(
    BuildContext context,
    AppLocalizations l10n,
    int number,
    SeacraftEncWaypoint waypoint,
  ) {
    final theme = Theme.of(context);
    final isSelected = settings.selectedWaypoint == number;
    final distance = encOffsetDistance(
      north: waypoint.north,
      east: waypoint.east,
    );
    final bearing = encOffsetBearing(
      north: waypoint.north,
      east: waypoint.east,
    );
    return Container(
      key: ValueKey('nav-track-console-waypoint-$number'),
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s8,
        vertical: Spacing.s6,
      ),
      decoration: isSelected
          ? BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(Radii.r8),
            )
          : null,
      child: Row(
        children: [
          SizedBox(
            width: Spacing.s24,
            child: Text('$number', style: theme.textTheme.labelLarge),
          ),
          Expanded(
            child: Text(
              waypoint.name ?? l10n.navTrack_console_waypoint('$number'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isSelected
                    ? theme.colorScheme.onSecondaryContainer
                    : null,
              ),
            ),
          ),
          const SizedBox(width: Spacing.s8),
          Text(
            l10n.navTrack_console_waypointOffset(
              units.formatDistance(distance),
              formatFixedForDisplay(bearing, 0),
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: isSelected
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
