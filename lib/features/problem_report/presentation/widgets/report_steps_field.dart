import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One row per step to reproduce, with rows added and removed.
class ReportStepsField extends StatefulWidget {
  const ReportStepsField({
    super.key,
    required this.initialSteps,
    required this.onChanged,
    required this.showErrors,
  });

  final List<String> initialSteps;
  final ValueChanged<List<String>> onChanged;

  /// Whether a row that is too long says so.
  final bool showErrors;

  @override
  State<ReportStepsField> createState() => ReportStepsFieldState();
}

/// A step's text and focus, which stay with it when rows above go.
class _StepRow {
  _StepRow([String text = '']) : controller = TextEditingController(text: text);

  final TextEditingController controller;
  final focus = FocusNode();

  String get text => controller.text;
  bool get isTooLong => text.runes.length > ReportLimits.step;

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

class ReportStepsFieldState extends State<ReportStepsField> {
  late final List<_StepRow> _rows = [
    for (final step in widget.initialSteps.isEmpty ? [''] : widget.initialSteps)
      _StepRow(step),
  ];

  /// Rows taken out while their field is still in the tree for this frame.
  final _removed = <_StepRow>[];
  _StepRow? _justAdded;

  /// The field of the first step that is too long.
  FocusNode? get firstInvalid =>
      _rows.where((row) => row.isTooLong).firstOrNull?.focus;

  @override
  void dispose() {
    for (final row in [..._rows, ..._removed]) {
      row.dispose();
    }
    super.dispose();
  }

  void _notify() => widget.onChanged([for (final row in _rows) row.text]);

  void _add() {
    setState(() => _rows.add(_justAdded = _StepRow()));
    _notify();
  }

  void _remove(_StepRow row) {
    setState(() {
      _rows.remove(row);
      _removed.add(row);
    });
    _notify();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.problemReport_stepsTitle,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: Spacing.s12),
        for (final (index, row) in _rows.indexed)
          Padding(
            key: ObjectKey(row),
            padding: const EdgeInsets.only(bottom: Spacing.s12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: row.controller,
                    focusNode: row.focus,
                    autofocus: identical(row, _justAdded),
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.problemReport_stepLabel(index + 1),
                      border: const OutlineInputBorder(),
                      errorText: widget.showErrors && row.isTooLong
                          ? l10n.problemReport_errorTooLong(ReportLimits.step)
                          : null,
                      errorMaxLines: 3,
                    ),
                    onChanged: (_) => _notify(),
                  ),
                ),
                if (_rows.length > 1)
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: l10n.problemReport_stepRemove(index + 1),
                    onPressed: () => _remove(row),
                  ),
              ],
            ),
          ),
        if (_rows.length < ReportLimits.steps)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l10n.problemReport_stepAdd),
              onPressed: _add,
            ),
          ),
      ],
    );
  }
}
