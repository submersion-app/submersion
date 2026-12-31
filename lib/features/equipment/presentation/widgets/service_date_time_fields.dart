import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A service record's date and, on a clock that counts dives or hours, its
/// optional time of day (issue #5851): the dives from that time on count
/// against the new interval; with no time, every dive that day does.
class ServiceDateTimeFields extends ConsumerWidget {
  const ServiceDateTimeFields({
    super.key,
    required this.date,
    required this.time,
    required this.showTime,
    required this.onPickDate,
    required this.onPickTime,
    required this.onClearTime,
  });

  final DateTime date;
  final ({int hour, int minute})? time;

  /// Whether the time field is offered: only a clock that counts usage
  /// splits the service day's dives.
  final bool showTime;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;
  final VoidCallback onClearTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    final dateField = Semantics(
      button: true,
      label: l10n.equipment_serviceDialog_serviceDateSemanticLabel,
      child: InkWell(
        onTap: onPickDate,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: l10n.equipment_serviceDialog_serviceDateLabel,
            prefixIcon: const Icon(Icons.calendar_today),
          ),
          child: Text(units.formatDate(date)),
        ),
      ),
    );
    if (!showTime) return dateField;

    final stated = time;
    final timeField = Semantics(
      button: true,
      label: l10n.equipment_serviceDialog_serviceTimeSemanticLabel,
      child: InkWell(
        key: const Key('service-record-time'),
        onTap: onPickTime,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: l10n.equipment_serviceDialog_serviceTimeLabel,
            prefixIcon: const Icon(Icons.schedule),
            suffixIcon: stated == null
                ? null
                : IconButton(
                    key: const Key('service-record-time-clear'),
                    tooltip: l10n.equipment_serviceDialog_serviceTimeClear,
                    icon: const Icon(Icons.close),
                    onPressed: onClearTime,
                  ),
          ),
          child: Text(
            stated == null
                ? l10n.equipment_serviceDialog_serviceTimeNotSet
                : units.formatTime(
                    DateTime(2000, 1, 1, stated.hour, stated.minute),
                  ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        dateField,
        const SizedBox(height: Spacing.s16),
        timeField,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s12,
            Spacing.s4,
            Spacing.s12,
            0,
          ),
          child: Text(
            l10n.equipment_serviceDialog_serviceTimeHelper,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
