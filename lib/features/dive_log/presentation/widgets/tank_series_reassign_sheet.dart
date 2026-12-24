import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/reassign_tank_picker.dart';
import 'package:submersion/features/dive_log/presentation/utils/cylinder_namer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// Lets the diver move a transmitter's pressure series to another cylinder
/// (issue #1314). Two tanks get a Swap; more get a per-row Move to. The
/// change is an exchange of the rows' computer bundles, so it survives
/// re-parse. [onExchange] holds it in the open Tanks card's sitting until
/// Save (issue #4527).
///
/// [listed] is every cylinder the opener shows, in its order, and [dive]
/// holds those a series may move between: a cylinder is called what it is
/// among all of [listed], so its number is the one on its row (issue #5806).
Future<void> showTankSeriesReassignSheet(
  BuildContext context,
  WidgetRef ref, {
  required Dive dive,
  required List<DiveTank> listed,
  required Map<String, List<TankPressurePoint>> tankPressures,
  required Future<void> Function(String tankIdA, String tankIdB) onExchange,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => _ReassignSheet(
      dive: dive,
      listed: listed,
      tankPressures: tankPressures,
      onExchange: onExchange,
    ),
  );
}

class _ReassignSheet extends ConsumerWidget {
  const _ReassignSheet({
    required this.dive,
    required this.listed,
    required this.tankPressures,
    required this.onExchange,
  });

  final Dive dive;
  final List<DiveTank> listed;
  final Map<String, List<TankPressurePoint>> tankPressures;
  final Future<void> Function(String tankIdA, String tankIdB) onExchange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    // In the order given: the cylinder editor hands its rows over as it
    // lists them, and the namer numbers them the same (issue #5806).
    final namer = CylinderNamer.watch(context, ref, listed, asListed: true);
    final tanks = dive.tanks;
    final withSeries = tanks
        .where((t) => (tankPressures[t.id] ?? const []).isNotEmpty)
        .toList();
    final twoOnly = withSeries.length == 2 && tanks.length == 2;

    // A shrink-wrapped list: sized to its rows on a two-tank dive, scrolling
    // once a many-cylinder dive would overflow the sheet.
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(
            l10n.diveLog_reassignSheet_title,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final tank in tanks)
            _row(context, ref, l10n, units, namer, tank, twoOnly),
          if (twoOnly) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                icon: const Icon(Icons.swap_vert),
                label: Text(l10n.diveLog_reassignSheet_swap),
                onPressed: () async {
                  Navigator.of(context).pop();
                  await onExchange(withSeries[0].id, withSeries[1].id);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    UnitFormatter units,
    CylinderNamer namer,
    DiveTank tank,
    bool twoOnly,
  ) {
    final points = tankPressures[tank.id] ?? const <TankPressurePoint>[];
    final serial = normalizeTransmitterSerial(tank.transmitterSerial);
    // No gas chip here, so the gas tells two of one size apart.
    final title = namer.titleWithGas(tank);
    final subtitle = points.isEmpty
        ? l10n.diveLog_reassignSheet_noSeries
        : '${units.formatPressure(points.first.pressure)} → '
              '${units.formatPressure(points.last.pressure)}, '
              '${l10n.diveLog_reassignSheet_readings(points.length)}'
              '${serial != null ? ', ${l10n.transmitters_serial(serial)}' : ''}';
    final showMove = !twoOnly && points.isNotEmpty;
    // "Move to" sits on its own line under the series summary rather than in
    // trailing: a ListTile lays trailing out at its natural width first, so a
    // translated label there starves the tank name (issue #2717).
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.show_chart),
      title: Text(title),
      subtitle: !showMove
          ? Text(subtitle)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle),
                TileSubtitleAction(
                  label: l10n.diveLog_reassignSheet_moveTo,
                  onPressed: () async {
                    final target = await showReassignTankPicker(
                      context,
                      ref,
                      diveId: dive.id,
                      excludeTankId: tank.id,
                      tanks: dive.tanks,
                      listed: listed,
                    );
                    if (target == null || !context.mounted) return;
                    Navigator.of(context).pop();
                    await onExchange(tank.id, target);
                  },
                ),
              ],
            ),
    );
  }
}
