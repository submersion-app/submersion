import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_move_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

Future<bool> showMoveDivesToDiver(
  BuildContext context,
  WidgetRef ref, {
  required List<String> diveIds,
  required String? fromDiverId,
}) async {
  if (diveIds.isEmpty || fromDiverId == null) return false;
  final divers = await ref.read(allDiversProvider.future);
  if (!context.mounted) return false;
  final targets = divers.where((d) => d.id != fromDiverId).toList();
  if (targets.isEmpty) return false;
  final target = await showDialog<Diver>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(context.l10n.diveLog_moveToDiver_dialogTitle),
      children: [
        for (final diver in targets)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, diver),
            child: Text(diver.name),
          ),
      ],
    ),
  );
  if (target == null || !context.mounted) return false;
  final assessment = await ref
      .read(diveMoveServiceProvider)
      .assess(diveIds: diveIds, toDiverId: target.id);
  if (!context.mounted || !assessment.canMove) return false;
  final keep = <String>{};
  final resolved = <String>{};
  if (assessment.conflicts.isNotEmpty) {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(context.l10n.diveLog_moveToDiver_dialogTitle),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(context.l10n.diveLog_moveToDiver_dialogBody),
                const SizedBox(height: 12),
                for (final conflict in assessment.conflicts)
                  CheckboxListTile(
                    value: keep.contains(conflict.key),
                    onChanged: (value) => setState(() {
                      resolved.add(conflict.key);
                      if (value == true) {
                        keep.add(conflict.key);
                      } else {
                        keep.remove(conflict.key);
                      }
                    }),
                    title: Text(conflict.name),
                    subtitle: Text(switch (conflict.kind) {
                      DiveMoveConflictKind.site =>
                        context.l10n.diveLog_moveToDiver_conflictSite,
                      DiveMoveConflictKind.trip =>
                        context.l10n.diveLog_moveToDiver_conflictTrip,
                      DiveMoveConflictKind.buddy =>
                        context.l10n.diveLog_moveToDiver_conflictBuddy,
                      DiveMoveConflictKind.tag =>
                        context.l10n.diveLog_moveToDiver_conflictTag,
                      DiveMoveConflictKind.diveType =>
                        context.l10n.diveLog_moveToDiver_conflictDiveType,
                      DiveMoveConflictKind.equipment =>
                        context.l10n.diveLog_moveToDiver_conflictEquipment,
                    }),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.l10n.common_action_cancel),
            ),
            FilledButton(
              onPressed: resolved.length == assessment.conflicts.length
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(context.l10n.equipment_transfer_confirm),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !context.mounted) return false;
  }
  try {
    await ref
        .read(diveMoveServiceProvider)
        .move(
          assessment: assessment,
          resolutions: {
            for (final conflict in assessment.conflicts)
              conflict.key: keep.contains(conflict.key)
                  ? DiveMoveResolution.keep
                  : DiveMoveResolution.remove,
          },
        );
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.common_error_tryAgain)),
      );
    }
    return false;
  }
}
