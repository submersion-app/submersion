import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/presentation/dive_day_availability.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';
import 'package:submersion/features/gps_log/presentation/gps_recording_actions.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/widgets/dive_mark_buttons.dart';
import 'package:submersion/features/gps_log/presentation/widgets/track_row_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Recording only makes sense on the device that goes on the boat.
/// defaultTargetPlatform (not dart:io) so widget tests can override it.
bool get canRecordGpsTracks =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Starts and stops the surface GPS logger (discussion #289), with the live
/// point count and last-fix age while a recording runs.
class GpsRecordCard extends ConsumerWidget {
  const GpsRecordCard({super.key});

  static String _formatAge(DateTime lastFixAt) {
    final age = DateTime.now().toUtc().difference(lastFixAt);
    if (age.inMinutes < 1) return '<1min';
    return formatCompactDuration(age);
  }

  /// Says why a recording did not start; a start that worked says nothing.
  static void _report(
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
    GpsStartOutcome outcome,
  ) {
    final message = switch (outcome) {
      GpsStartOutcome.started => null,
      GpsStartOutcome.locationOff => l10n.gpsLogger_locationOff,
      GpsStartOutcome.permissionDenied => l10n.gpsLogger_permissionDenied,
    };
    if (message == null) return;
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// "Entered water" with nothing recording (issue #637): the recording
  /// starts first, and the draft is made either way.
  Future<void> _enterWater(
    BuildContext context,
    WidgetRef ref,
    String diverId,
  ) async {
    final l10n = context.l10n;
    // Read before any await: the card may rebuild or leave the tree while
    // the permission prompt is up.
    final messenger = ScaffoldMessenger.of(context);
    _report(
      messenger,
      l10n,
      await enterWaterStartingRecording(ref, l10n, diverId),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    _report(messenger, l10n, await startGpsRecording(ref, l10n));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final recorder = ref.watch(gpsTrackRecorderProvider);
    final state = ref.watch(gpsRecorderStateProvider).value ?? recorder.state;
    final recording = state.status == GpsRecorderStatus.recording;
    final units = ref.watch(unitFormatterProvider);
    final diverId = ref.watch(currentDiverIdProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (recording) ...[
              Text(
                l10n.gpsLogger_recordingStatus(state.pointCount),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                state.lastFixAt != null
                    ? l10n.gpsLogger_lastFix(
                        _formatAge(state.lastFixAt!),
                        units.formatDistance(state.lastFixAccuracy ?? 0),
                      )
                    : l10n.gpsLogger_noFixYet,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              const DiveMarkButtons(),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.stop),
                label: Text(l10n.gpsLogger_stopButton),
                onPressed: () => stopGpsRecording(context, ref),
              ),
            ] else ...[
              FilledButton.icon(
                icon: const Icon(Icons.gps_fixed),
                label: Text(l10n.gpsLogger_startButton),
                onPressed: () => _start(context, ref),
              ),
              if (diverId != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.scuba_diving),
                  label: Text(l10n.gpsLogger_enteredWater),
                  onPressed: () => _enterWater(context, ref, diverId),
                ),
              ],
            ],
            // The same marks on one big-button screen (issue #6052), on
            // the devices that record.
            if (diveDayAvailable(ref.watch(deviceCapabilitiesProvider))) ...[
              const SizedBox(height: Spacing.s8),
              OutlinedButton.icon(
                icon: const Icon(Icons.sailing),
                label: Text(l10n.diveDay_open),
                onPressed: () => context.push(kDiveDayLocation),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
