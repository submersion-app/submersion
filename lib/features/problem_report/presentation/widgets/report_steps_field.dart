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
  State<ReportStepsField> createState() => _ReportStepsFieldState();
}

class _ReportStepsFieldState extends State<ReportStepsField> {
  late final List<TextEditingController> _rows = [
    for (final step in widget.initialSteps.isEmpty ? [''] : widget.initialSteps)
      TextEditingController(text: step),
  ];

  /// Rows taken out while their field is still in the tree for this frame.
  final _removed = <TextEditingController>[];
  TextEditingController? _justAdded;

  @override
  void dispose() {
    for (final row in [..._rows, ..._removed]) {
      row.dispose();
    }
    super.dispose();
  }

  void _notify() => widget.onChanged([for (final row in _rows) row.text]);

  void _add() {
    setState(() => _rows.add(_justAdded = TextEditingController()));
    _notify();
  }

  void _remove(TextEditingController row) {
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
                    controller: row,
                    autofocus: identical(row, _justAdded),
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.problemReport_stepLabel(index + 1),
                      border: const OutlineInputBorder(),
                      errorText:
                          widget.showErrors &&
                              row.text.runes.length > ReportLimits.step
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
