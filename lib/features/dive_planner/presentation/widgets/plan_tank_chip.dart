import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One cylinder of a dive plan as a chip: its name, role glyph, gas,
/// pressure and size, and a MOD set by hand (issue #3567). Tapping it edits
/// the cylinder; the close icon, when [onDelete] is set, removes it.
class PlanTankChip extends StatelessWidget {
  final DiveTank tank;

  /// The role the plan derives for [tank], shown as the avatar glyph.
  final TankRole role;
  final UnitFormatter units;

  /// Null shows the tank read-only, as on a logged dive.
  final VoidCallback? onEdit;

  /// Replaces the start pressure on the second line, such as a logged
  /// tank's start and end; null shows the start pressure.
  final String? pressureLabel;
  final VoidCallback? onDelete;

  /// The loop role printed ahead of the pressure line on a CCR plan's
  /// diluent and oxygen chips, so a named cylinder still says which slot it
  /// fills (#3220). Null on every other chip.
  final String? roleBadge;

  /// "MOD 21m" when the diver set this tank's MOD by hand, else null: a
  /// default is not news, an override is (issue #3567).
  final String? modLabel;

  /// Whether that MOD is deeper than the tank's ppO2 limit allows.
  final bool modExceedsLimit;

  const PlanTankChip({
    super.key,
    required this.tank,
    required this.role,
    required this.units,
    required this.onEdit,
    this.onDelete,
    this.pressureLabel,
    this.roleBadge,
    this.modLabel,
    this.modExceedsLimit = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final tankSize = units.formatTankVolume(tank.volume, tank.workingPressure);
    final roleName = role.localizedName(context.l10n);
    // The avatar shows the role, not the gas initial it used to, so a named
    // cylinder carries its gas on the second line; an unnamed one is already
    // titled by its gas.
    final gas = tank.name == null ? null : tank.gasMix.name;
    final details = [
      ?gas,
      pressureLabel ?? units.formatPressure(tank.startPressure),
      tankSize,
      ?modLabel,
    ];
    // The screen-reader label already names the role, so the loop-slot badge
    // is added to the visible line only.
    final tankLabel = [
      tank.name ?? tank.gasMix.name,
      roleName,
      ...details,
    ].join(', ');

    final avatar = CircleAvatar(
      backgroundColor: theme.colorScheme.primaryContainer,
      child: ExcludeSemantics(
        child: Icon(
          role.icon,
          size: 16,
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
    );
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tank.name ?? tank.gasMix.name),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Flexible, so a long line still wraps in a narrow chip as
            // it did before the warning icon shared its row.
            Flexible(
              child: Text(
                [?roleBadge, ...details].join(' • '),
                style: modExceedsLimit
                    ? theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      )
                    : theme.textTheme.bodySmall,
              ),
            ),
            if (modExceedsLimit) ...[
              const SizedBox(width: 4),
              ExcludeSemantics(
                child: Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ],
    );

    final freshLabel = _RemeasuredOnFontChange(child: label);

    return Semantics(
      label: tankLabel,
      child: onEdit == null
          // Read-only, as on a logged dive: a plain chip, which does not grey
          // itself out as an input chip with nothing to do would.
          ? Chip(avatar: avatar, label: freshLabel)
          : InputChip(
              avatar: avatar,
              label: freshLabel,
              onPressed: onEdit,
              deleteIcon: onDelete != null
                  ? const Icon(Icons.close, size: 18)
                  : null,
              onDeleted: onDelete,
            ),
    );
  }
}

/// Rebuilds [child] from fresh render objects whenever a font finishes
/// loading (issue #5473).
///
/// A chip caps its label at a height it measures with a dry layout, and a
/// [Text] answers that from a measurement it keeps until its text changes: a
/// font that arrives later, such as the fallback a web build fetches for the
/// subscript in "O₂ Supply", re-lays the text out but leaves that
/// measurement stale. A line that now mixes two fonts is taller than it was,
/// and the label overflows the old cap. A new key replaces the label's
/// render objects, so the chip measures the text as it is now drawn.
class _RemeasuredOnFontChange extends StatefulWidget {
  final Widget child;

  const _RemeasuredOnFontChange({required this.child});

  @override
  State<_RemeasuredOnFontChange> createState() =>
      _RemeasuredOnFontChangeState();
}

class _RemeasuredOnFontChangeState extends State<_RemeasuredOnFontChange> {
  int _fontGeneration = 0;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  void _fontsChanged() => setState(() => _fontGeneration++);

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_fontGeneration), child: widget.child);
}
