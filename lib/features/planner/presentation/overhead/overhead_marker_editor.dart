import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_passage_fields.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the marker editor returns: the edited marker, or a request to
/// remove it.
sealed class MarkerEdit {
  const MarkerEdit();
}

class MarkerSaved extends MarkerEdit {
  const MarkerSaved(this.marker);
  final RouteMarker marker;
}

class MarkerRemoved extends MarkerEdit {
  const MarkerRemoved();
}

/// Opens the editor for [marker] (issue #5534, D21). [knownLabels] are the
/// junction names used before it, offered for "back to" and for joining a
/// junction already passed. [isNew] hides the remove action.
Future<MarkerEdit?> showOverheadMarkerEditor(
  BuildContext context, {
  required RouteMarker marker,
  required List<String> knownLabels,
  required OverheadUnits units,
  required bool isNew,
}) => showDialog<MarkerEdit>(
  context: context,
  builder: (context) => _MarkerEditor(
    marker: marker,
    knownLabels: knownLabels,
    units: units,
    isNew: isNew,
  ),
);

class _MarkerEditor extends StatefulWidget {
  const _MarkerEditor({
    required this.marker,
    required this.knownLabels,
    required this.units,
    required this.isNew,
  });

  final RouteMarker marker;
  final List<String> knownLabels;
  final OverheadUnits units;
  final bool isNew;

  @override
  State<_MarkerEditor> createState() => _MarkerEditorState();
}

class _MarkerEditorState extends State<_MarkerEditor> {
  late final _label = TextEditingController(text: widget.marker.label);
  late RouteMarker _draft = widget.marker;

  /// Keys so Save can commit a value still being typed: on a touch screen
  /// tapping a button leaves the focus in the box, and a value out of its
  /// range reaches [_draft] only on a commit.
  final _heading = GlobalKey<PlanNumberFieldState>();
  final _current = GlobalKey<PlanNumberFieldState>();

  void _save() {
    _heading.currentState?.commit();
    _current.currentState?.commit();
    final bend = _draft.kind == RouteMarkerKind.bend;
    Navigator.of(
      context,
    ).pop(MarkerSaved(_draft.copyWith(label: bend ? '' : _label.text.trim())));
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  bool get _valid {
    if (_draft.kind == RouteMarkerKind.bend) return true;
    final label = _label.text.trim();
    if (label.isEmpty) return false;
    return _draft.kind == RouteMarkerKind.junction ||
        widget.knownLabels.contains(label);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final turnBack = _draft.kind == RouteMarkerKind.turnBack;
    final bend = _draft.kind == RouteMarkerKind.bend;
    return AlertDialog(
      title: Text(l10n.plannerOverhead_marker_title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<RouteMarkerKind>(
              segments: [
                ButtonSegment(
                  value: RouteMarkerKind.junction,
                  label: Text(l10n.plannerOverhead_marker_junction),
                ),
                ButtonSegment(
                  value: RouteMarkerKind.turnBack,
                  label: Text(l10n.plannerOverhead_marker_turnBack),
                ),
                ButtonSegment(
                  value: RouteMarkerKind.bend,
                  label: Text(l10n.plannerOverhead_marker_bend),
                ),
              ],
              selected: {_draft.kind},
              onSelectionChanged: (s) =>
                  setState(() => _draft = _draft.copyWith(kind: s.single)),
            ),
            const SizedBox(height: Spacing.s12),
            if (bend)
              Text(
                l10n.plannerOverhead_marker_bendHelp,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              TextField(
                key: const Key('overheadMarkerLabel'),
                controller: _label,
                maxLength: RouteMarker.maxLabelLength,
                decoration: InputDecoration(
                  labelText: l10n.plannerOverhead_marker_label,
                  helperText: turnBack
                      ? l10n.plannerOverhead_marker_turnBackHelp
                      : l10n.plannerOverhead_marker_labelHelp,
                  helperMaxLines: 8,
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (!bend && widget.knownLabels.isNotEmpty)
              Wrap(
                spacing: Spacing.s8,
                children: [
                  for (final label in widget.knownLabels)
                    ChoiceChip(
                      label: Text(label),
                      selected: _label.text.trim() == label,
                      onSelected: (_) => setState(() => _label.text = label),
                    ),
                ],
              ),
            const SizedBox(height: Spacing.s12),
            Text(
              l10n.plannerOverhead_marker_nextPassage,
              style: theme.textTheme.titleSmall,
            ),
            OverheadPassageFields(
              info: _draft.next,
              units: widget.units,
              headingKey: _heading,
              currentKey: _current,
              onEdit: (edit) => setState(
                () => _draft = _draft.copyWith(next: edit(_draft.next)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            onPressed: () => Navigator.of(context).pop(const MarkerRemoved()),
            child: Text(l10n.plannerOverhead_marker_delete),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const Key('overheadMarkerSave'),
          onPressed: _valid ? _save : null,
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
