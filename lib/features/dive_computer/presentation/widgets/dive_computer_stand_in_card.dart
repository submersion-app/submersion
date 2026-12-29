import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_stand_in_sitting.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Sidemount with a stand-in gas (issue #5484): for a computer with no
/// sidemount mode, whose diver logs a sidemount pair as two gases. On, a
/// download or re-parse of a dive with two close mixes gives the stand-in
/// cylinder the real gas and makes the pair Sidemount Left and Right.
///
/// [shown] is the choice to show; [onChanged], null while the page is locked
/// or the card closed, takes a new one. [stored] is the saved choice:
/// [onApplyPast] runs it, so it is offered only while it is on and the card
/// holds no other.
class DiveComputerStandInCard extends StatelessWidget {
  const DiveComputerStandInCard({
    super.key,
    required this.shown,
    required this.stored,
    this.onChanged,
    this.onApplyPast,
  });

  final StandInChoice shown;
  final StandInChoice stored;
  final ValueChanged<StandInChoice>? onChanged;
  final VoidCallback? onApplyPast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final change = onChanged;

    DropdownButton<int> slotPicker({
      required Key key,
      required int value,
      required String Function(int slot) label,
      required StandInChoice Function(int slot) choose,
    }) => DropdownButton<int>(
      key: key,
      value: value,
      items: [
        for (final slot in const [0, 1])
          DropdownMenuItem(value: slot, child: Text(label(slot))),
      ],
      onChanged: change == null
          ? null
          : (slot) {
              if (slot != null) change(choose(slot));
            },
    );

    String transmitter(int slot) =>
        l10n.diveComputer_standIn_transmitter(slot + 1);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const ValueKey('dive_computer_stand_in'),
            title: Text(
              l10n.diveComputer_standIn_title,
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(l10n.diveComputer_standIn_subtitle),
            value: shown.on,
            onChanged: change == null
                ? null
                : (on) => change((
                    on: on,
                    realSlot: shown.realSlot,
                    leftSlot: shown.leftSlot,
                  )),
          ),
          if (shown.on) ...[
            ListTile(
              title: Text(l10n.diveComputer_standIn_realGas),
              trailing: slotPicker(
                key: const ValueKey('stand_in_real_slot'),
                value: shown.realSlot,
                label: transmitter,
                choose: (slot) =>
                    (on: true, realSlot: slot, leftSlot: shown.leftSlot),
              ),
            ),
            ListTile(
              title: Text(l10n.diveComputer_standIn_transmitter1Side),
              // Transmitter 1 is on the left when the left slot is 0.
              trailing: slotPicker(
                key: const ValueKey('stand_in_left_slot'),
                value: shown.leftSlot,
                label: (slot) => slot == 0
                    ? l10n.diveComputer_standIn_left
                    : l10n.diveComputer_standIn_right,
                choose: (slot) =>
                    (on: true, realSlot: shown.realSlot, leftSlot: slot),
              ),
            ),
          ],
          if (stored.on && shown == stored && onApplyPast != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                Spacing.s8,
                0,
                Spacing.s8,
                Spacing.s8,
              ),
              child: TextButton(
                key: const ValueKey('stand_in_apply_past'),
                onPressed: onApplyPast,
                child: Text(l10n.diveComputer_standIn_applyPast),
              ),
            ),
        ],
      ),
    );
  }
}
