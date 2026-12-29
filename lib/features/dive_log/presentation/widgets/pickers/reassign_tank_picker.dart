import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/utils/cylinder_namer.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Simple picker listing the dive's other tanks for a series reassignment.
/// Shared by the data-quality inbox repair and the cylinders card sheet.
///
/// Only tanks attributed to the same computer as the source are offered:
/// re-parse keys an explicit source index on `(computerId, index)`, so a
/// series moved onto another computer's row, or onto an unattributed manual
/// row, would be handed back to a fresh row on the next re-parse.
Future<String?> showReassignTankPicker(
  BuildContext context,
  WidgetRef ref, {
  required String diveId,
  required String excludeTankId,
  List<DiveTank>? tanks,
  List<DiveTank>? listed,
}) async {
  // [tanks] are the cylinders an editing sitting offers, in the order it
  // lists them; otherwise the dive's, as its Cylinders card lists them.
  // [listed] are all the sitting lists, when it offers only some of them:
  // each is numbered by its place among those (issue #5806).
  final offered =
      tanks ?? (await ref.read(diveProvider(diveId).future))?.tanks.inGasOrder;
  if (offered == null || !context.mounted) return null;
  final source = offered.where((t) => t.id == excludeTankId).firstOrNull;
  final candidates = offered
      .where((t) => t.id != excludeTankId)
      .where((t) => source == null || t.computerId == source.computerId)
      .toList();
  if (candidates.isEmpty) return null;
  final namer = CylinderNamer.read(
    context,
    ref,
    listed ?? offered,
    asListed: true,
  );
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.l10n.dataQuality_repairLabel_reassignSeries),
      children: [
        for (final t in candidates)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(t.id),
            // No gas chip here, so the gas tells two of one size apart.
            child: Text(namer.titleWithGas(t)),
          ),
      ],
    ),
  );
}
