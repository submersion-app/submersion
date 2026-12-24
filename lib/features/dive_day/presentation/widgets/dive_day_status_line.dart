import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Whether the day's GPS track is being recorded (issue #6052), as an icon
/// and words: recording with its point count, waiting for a first fix, or
/// not recording.
class DiveDayStatusLine extends ConsumerWidget {
  const DiveDayStatusLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = ref.watch(activeGpsRecordingProvider);
    final (IconData icon, Color color, String text) = switch (state) {
      null => (
        Icons.gps_off,
        scheme.onSurfaceVariant,
        l10n.diveDay_status_notRecording,
      ),
      final s when s.lastFixAt == null && s.pointCount == 0 => (
        Icons.gps_not_fixed,
        scheme.onSurfaceVariant,
        l10n.gpsLogger_noFixYet,
      ),
      final s => (
        Icons.fiber_manual_record,
        scheme.error,
        l10n.gpsLogger_recordingStatus(s.pointCount),
      ),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: color, size: _iconSize),
        const SizedBox(width: Spacing.s8),
        Flexible(
          child: Text(
            text,
            style: theme.textTheme.titleSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// A little smaller than the default icon, to sit on one line of text.
const double _iconSize = 18;
