import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The first of T1, T2, ... no T in [used] has, offered for a new one.
String nextJunctionLabel(Iterable<String> used) {
  final taken = used.toSet();
  var n = 1;
  while (taken.contains('T$n')) {
    n++;
  }
  return 'T$n';
}

/// Asks for the name of a T reached (issue #6156) and returns it, or null
/// when the diver cancels. [knownLabels] are the Ts reached before it: one of
/// them means the team is back there by another passage. [editing] a T
/// already in the list, the dialog says so.
Future<String?> showOverheadJunctionEditor(
  BuildContext context, {
  required String label,
  required List<String> knownLabels,
  bool editing = false,
}) => showDialog<String>(
  context: context,
  builder: (context) =>
      _JunctionEditor(label: label, knownLabels: knownLabels, editing: editing),
);

class _JunctionEditor extends StatefulWidget {
  const _JunctionEditor({
    required this.label,
    required this.knownLabels,
    required this.editing,
  });

  final String label;
  final List<String> knownLabels;
  final bool editing;

  @override
  State<_JunctionEditor> createState() => _JunctionEditorState();
}

class _JunctionEditorState extends State<_JunctionEditor> {
  late final _label = TextEditingController(text: widget.label);

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  bool get _valid => isJunctionLabel(_label.text);

  void _save() {
    if (_valid) Navigator.of(context).pop(_label.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(
        widget.editing
            ? l10n.plannerOverhead_t_edit
            : l10n.plannerOverhead_t_add,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('overheadJunctionLabel'),
              controller: _label,
              maxLength: RouteMarker.maxLabelLength,
              decoration: InputDecoration(
                labelText: l10n.plannerOverhead_marker_label,
                helperText: l10n.plannerOverhead_marker_labelHelp,
                helperMaxLines: 8,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
            if (widget.knownLabels.isNotEmpty)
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
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const Key('overheadJunctionSave'),
          onPressed: _valid ? _save : null,
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
