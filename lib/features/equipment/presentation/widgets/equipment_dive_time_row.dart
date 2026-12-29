import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_dive_hours.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';

/// The Details editor's row with the total time of the dives in the Dives
/// row above it (issue #3550). The item's page shows the same figure in its
/// header (`EquipmentHeaderFigures`), and both read as the Exposure card's
/// hours do. Nothing is drawn until there is a time to show:
/// no dives, dives with no recorded length, a failed read, or a read still
/// in flight, which would otherwise flash a row that may never fill in.
class EquipmentDiveTimeRow extends ConsumerWidget {
  final String equipmentId;

  const EquipmentDiveTimeRow({super.key, required this.equipmentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref
        .watch(equipmentDiveTimeProvider(equipmentId))
        .maybeWhen(data: (value) => value, orElse: () => 0);
    if (seconds <= 0) return const SizedBox.shrink();
    return DetailRow.text(
      label: context.l10n.equipment_detail_diveTimeLabel,
      value: equipmentDiveHoursText(context.l10n, seconds),
      valueStyle: Theme.of(context).textTheme.bodyMedium,
    );
  }
}
