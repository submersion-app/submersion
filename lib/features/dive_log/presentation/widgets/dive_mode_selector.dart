import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';

/// A segmented button for selecting the dive mode (OC, CCR, SCR).
///
/// This widget provides a clear, visual way for divers to specify their
/// breathing apparatus type, which affects how ppO₂ and gas consumption
/// are calculated throughout the profile analysis.
class DiveModeSelector extends StatelessWidget {
  /// The currently selected dive mode.
  final DiveMode selectedMode;

  /// Callback when the mode changes.
  final ValueChanged<DiveMode> onChanged;

  /// Whether the selector is enabled.
  final bool enabled;

  /// Renders only the segmented button (no title, no description) so the
  /// selector can sit on the trailing side of a form row.
  final bool dense;

  const DiveModeSelector({
    super.key,
    required this.selectedMode,
    required this.onChanged,
    this.enabled = true,
    this.dense = false,
  });

  /// Localized one-line description of [mode], for captions outside this
  /// widget (e.g. under a dense mode row).
  static String descriptionFor(BuildContext context, DiveMode mode) {
    switch (mode) {
      case DiveMode.oc:
        return context.l10n.diveLog_diveMode_ocDescription;
      case DiveMode.ccr:
        return context.l10n.diveLog_diveMode_ccrDescription;
      case DiveMode.scr:
        return context.l10n.diveLog_diveMode_scrDescription;
      case DiveMode.gauge:
        return context.l10n.diveLog_diveMode_gaugeDescription;
      case DiveMode.freedive:
        return context.l10n.diveLog_diveMode_freediveDescription;
      case DiveMode.snorkeling:
        return context.l10n.diveLog_diveMode_snorkelingDescription;
      case DiveMode.unspecified:
        return context.l10n.diveLog_diveMode_unspecifiedDescription;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selector = SegmentedButton<DiveMode>(
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: DiveMode.values.map((mode) {
        // Text-only: an icon plus a label (up to "GAUGE") does not fit four
        // segments on a phone and wraps the label mid-word. The caption below
        // and the tooltip already convey what each mode is.
        return ButtonSegment<DiveMode>(
          value: mode,
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(mode.localizedName(context.l10n), maxLines: 1),
          ),
          tooltip: mode.localizedName(context.l10n),
        );
      }).toList(),
      selected: {selectedMode},
      onSelectionChanged: enabled
          ? (selection) {
              if (selection.isNotEmpty) {
                onChanged(selection.first);
              }
            }
          : null,
      showSelectedIcon: false,
    );
    if (dense) return selector;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.diveLog_diveMode_title,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        selector,
        const SizedBox(height: 4),
        Semantics(
          label:
              'Selected mode: ${selectedMode.name.toUpperCase()}, ${descriptionFor(context, selectedMode)}',
          child: Text(
            descriptionFor(context, selectedMode),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
