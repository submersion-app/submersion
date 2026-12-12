import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the editor for [buddy]; the edited diver, or null when cancelled.
Future<OverheadBuddy?> showOverheadBuddyEditor(
  BuildContext context, {
  required OverheadBuddy buddy,
  required OverheadUnits units,
}) => showDialog<OverheadBuddy>(
  context: context,
  builder: (context) => _BuddyEditor(buddy: buddy, units: units),
);

class _BuddyEditor extends StatefulWidget {
  const _BuddyEditor({required this.buddy, required this.units});

  final OverheadBuddy buddy;
  final OverheadUnits units;

  @override
  State<_BuddyEditor> createState() => _BuddyEditorState();
}

class _BuddyEditorState extends State<_BuddyEditor> {
  late final _name = TextEditingController(text: widget.buddy.name);
  late OverheadBuddy _draft = widget.buddy;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = widget.units;
    final d = _draft;
    return AlertDialog(
      title: Text(l10n.plannerOverhead_buddy_title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('overheadBuddyName'),
              controller: _name,
              decoration: InputDecoration(
                labelText: l10n.plannerOverhead_buddy_name,
              ),
              maxLength: 40,
            ),
            const SizedBox(height: Spacing.s8),
            PlanNumberField(
              label: l10n.plannerOverhead_buddy_sac,
              value: units.sacDisplay(d.sacLitersPerMinute),
              hintValue: units.sacDisplay(d.sacLitersPerMinute),
              suffixText: units.sacSymbol,
              decimals: units.units.rmvDecimals,
              min: 0.1,
              allowEmpty: false,
              onChanged: (v) {
                if (v == null || v <= 0) return;
                setState(
                  () => _draft = d.copyWith(
                    sacLitersPerMinute: units.sacLitersPerMin(v),
                  ),
                );
              },
            ),
            PlanNumberField(
              label: l10n.plannerOverhead_buddy_start,
              value: units.pressureDisplay(d.startBar),
              hintValue: units.pressureDisplay(d.startBar),
              suffixText: units.pressureSymbol,
              decimals: 0,
              min: 1,
              allowEmpty: false,
              onChanged: (v) {
                if (v == null || v <= 0) return;
                final start = units.pressureBar(v);
                setState(
                  () => _draft = d.copyWith(
                    startBar: start,
                    reserveBar: d.reserveBar.clamp(0, start).toDouble(),
                  ),
                );
              },
            ),
            PlanNumberField(
              label: l10n.plannerOverhead_buddy_cylinder,
              value: units.cylinderDisplay(d.cylinderLiters, d.startBar),
              hintValue: units.cylinderDisplay(d.cylinderLiters, d.startBar),
              suffixText: units.cylinderSymbol,
              decimals: units.imperialVolume ? 0 : 1,
              min: 0.1,
              allowEmpty: false,
              onChanged: (v) {
                if (v == null || v <= 0) return;
                setState(
                  () => _draft = d.copyWith(
                    cylinderLiters: units.cylinderLiters(v, d.startBar),
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.s8),
              child: Text(
                l10n.plannerOverhead_buddy_cylinderHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            PlanNumberField(
              label: l10n.plannerOverhead_buddy_reserve,
              value: units.pressureDisplay(d.reserveBar),
              hintValue: units.pressureDisplay(d.reserveBar),
              suffixText: units.pressureSymbol,
              decimals: 0,
              min: 0,
              max: units.pressureDisplay(d.startBar),
              allowEmpty: false,
              onChanged: (v) {
                if (v == null) return;
                setState(
                  () => _draft = d.copyWith(
                    reserveBar: units
                        .pressureBar(v)
                        .clamp(0, d.startBar)
                        .toDouble(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const Key('overheadBuddySave'),
          onPressed: () => Navigator.of(
            context,
          ).pop(_draft.copyWith(name: _name.text.trim())),
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
