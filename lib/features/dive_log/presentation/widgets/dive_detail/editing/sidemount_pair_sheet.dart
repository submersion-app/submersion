import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the diver chose for a sidemount pair: the cylinder whose gas both
/// carry, and the one on the left.
typedef SidemountPairChoice = ({String realTankId, String leftTankId});

/// Asks which cylinder of [pair] holds the real gas and which is on the left
/// (issue #5484), naming each with [nameOf] as the cylinders card does.
/// [initial] is the starting choice. Null when the diver dismisses it.
Future<SidemountPairChoice?> showSidemountPairSheet(
  BuildContext context, {
  required SidemountPair pair,
  required String Function(DiveTank tank) nameOf,
  required SidemountPairChoice initial,
}) => showModalBottomSheet<SidemountPairChoice>(
  context: context,
  showDragHandle: true,
  builder: (context) =>
      _SidemountPairSheet(pair: pair, nameOf: nameOf, initial: initial),
);

class _SidemountPairSheet extends StatefulWidget {
  const _SidemountPairSheet({
    required this.pair,
    required this.nameOf,
    required this.initial,
  });

  final SidemountPair pair;
  final String Function(DiveTank tank) nameOf;
  final SidemountPairChoice initial;

  @override
  State<_SidemountPairSheet> createState() => _SidemountPairSheetState();
}

class _SidemountPairSheetState extends State<_SidemountPairSheet> {
  late String _real = widget.initial.realTankId;
  late String _left = widget.initial.leftTankId;

  Widget _choice({
    required Key key,
    required String label,
    required String selected,
    required ValueChanged<String> onChanged,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.titleSmall),
        const SizedBox(height: Spacing.s8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            key: key,
            showSelectedIcon: false,
            segments: [
              for (final tank in [widget.pair.first, widget.pair.second])
                ButtonSegment(value: tank.id, label: Text(widget.nameOf(tank))),
            ],
            selected: {selected},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Spacing.s16,
          0,
          Spacing.s16,
          Spacing.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.diveLog_tank_sidemountSheetTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: Spacing.s16),
            _choice(
              key: const ValueKey('sidemount_real_gas'),
              label: l10n.diveLog_tank_sidemountRealGas,
              selected: _real,
              onChanged: (id) => setState(() => _real = id),
            ),
            const SizedBox(height: Spacing.s16),
            _choice(
              key: const ValueKey('sidemount_left'),
              label: l10n.diveLog_tank_sidemountLeft,
              selected: _left,
              onChanged: (id) => setState(() => _left = id),
            ),
            const SizedBox(height: Spacing.s16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: () => Navigator.of(
                  context,
                ).pop((realTankId: _real, leftTankId: _left)),
                child: Text(l10n.diveLog_tank_sidemountApply),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
