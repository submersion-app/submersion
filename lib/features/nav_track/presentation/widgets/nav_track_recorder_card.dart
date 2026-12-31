import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/bidi_isolate.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/domain/nav_track_battery_reading.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_console_settings_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The device that recorded the track (the navigation console, e.g. a
/// Seacraft ENC) with its battery over the track (#4100).
///
/// Kept apart from the route figures and from the equipment card: the
/// voltage is the console's own cell, not the route's and not the
/// scooter's. A source that logs no battery shows its name alone.
///
/// A Seacraft ENC route with the console's `.T` file also shows the
/// console's settings and dive plan under the battery (#5921).
class NavTrackRecorderCard extends StatelessWidget {
  const NavTrackRecorderCard({
    super.key,
    required this.route,
    this.consoleSettings,
    this.units,
  }) : assert(consoleSettings == null || units != null);

  final NavTrack route;

  /// The console's settings and plan, or null to show none.
  final SeacraftEncSettings? consoleSettings;

  /// Units for [consoleSettings]; required with them.
  final UnitFormatter? units;

  @override
  Widget build(BuildContext context) {
    final battery = NavTrackBatteryReading.of(route.points);
    return Card(
      key: const ValueKey('nav-track-recorder-card'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.explore_outlined),
            title: Text(route.source.label),
            subtitle: battery == null
                ? null
                : Text(
                    context.l10n.navTrack_detail_battery(
                      formatFixedForDisplay(battery.start, 2),
                      formatFixedForDisplay(battery.end, 2),
                      isolateForDirection(
                        formatSignedVolts(battery.change),
                        Directionality.of(context),
                      ),
                    ),
                  ),
          ),
          // Only with a row or a plan to show: an empty or unknown .T still
          // parses, and would leave a bare heading.
          if (consoleSettings case final settings?
              when NavTrackConsoleSettingsView.showsAnything(settings)) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(Spacing.s16),
              child: NavTrackConsoleSettingsView(
                settings: settings,
                units: units!,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// [volts] with two decimals and a sign, "+0.05" or "-0.12". The sign
/// follows the rounded figure, so a change too small to show reads "0.00"
/// rather than "+0.00" or "-0.00".
@visibleForTesting
String formatSignedVolts(double volts) {
  final magnitude = volts.abs().toStringAsFixed(2);
  final sign = double.parse(magnitude) == 0 ? '' : (volts > 0 ? '+' : '-');
  return '$sign${localiseDecimalText(magnitude)}';
}
