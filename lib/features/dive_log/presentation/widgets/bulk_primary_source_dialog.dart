import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';
import 'package:submersion/features/dive_log/domain/services/source_name_resolver.dart';
import 'package:submersion/features/dive_log/presentation/helpers/source_name_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks which computer the selected dives take as their primary source, and
/// says for each how many dives it switches and skips (issue #6318). Null
/// when the diver backs out. [choices] is never empty.
Future<PrimarySourceChoice?> showBulkPrimarySourceDialog(
  BuildContext context,
  List<PrimarySourceChoice> choices,
) => showDialog<PrimarySourceChoice>(
  context: context,
  builder: (_) => BulkPrimarySourceDialog(choices: choices),
);

class BulkPrimarySourceDialog extends StatefulWidget {
  const BulkPrimarySourceDialog({super.key, required this.choices});

  final List<PrimarySourceChoice> choices;

  @override
  State<BulkPrimarySourceDialog> createState() =>
      _BulkPrimarySourceDialogState();
}

class _BulkPrimarySourceDialogState extends State<BulkPrimarySourceDialog> {
  late PrimarySourceChoice _chosen = widget.choices.first;

  /// The computer's name, with its serial number or file where another
  /// choice reads the same: a file import and a download of one computer
  /// are registered as two.
  String _nameOf(PrimarySourceChoice choice, SourceNameLabels labels) {
    final name = resolveSourceName(choice.source, labels);
    final shared = widget.choices.any(
      (c) =>
          c.computerId != choice.computerId &&
          resolveSourceName(c.source, labels) == name,
    );
    final detail = shared
        ? choice.source.computerSerial ?? choice.source.sourceFileName
        : null;
    return detail == null ? name : '$name ($detail)';
  }

  String _countsOf(PrimarySourceChoice choice) {
    final l10n = context.l10n;
    return [
      l10n.diveLog_primarySource_switched(choice.switches.length),
      if (choice.alreadyPrimary > 0)
        l10n.diveLog_primarySource_skippedAlready(choice.alreadyPrimary),
      if (choice.withoutData > 0)
        l10n.diveLog_primarySource_skippedNoData(choice.withoutData),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = sourceNameLabelsFor(context);
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.diveLog_selection_tooltip_setPrimarySource),
      contentPadding: const EdgeInsets.symmetric(vertical: Spacing.s16),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s24),
            child: Text(
              '${l10n.diveLog_primarySource_body}\n\n'
              '${l10n.diveLog_primarySource_computerShown}\n\n'
              '${l10n.diveLog_primarySource_olderEdits}',
            ),
          ),
          const SizedBox(height: Spacing.s8),
          RadioGroup<PrimarySourceChoice>(
            groupValue: _chosen,
            onChanged: (choice) {
              if (choice != null) setState(() => _chosen = choice);
            },
            child: Column(
              children: [
                for (final choice in widget.choices)
                  RadioListTile<PrimarySourceChoice>(
                    value: choice,
                    title: Text(_nameOf(choice, labels)),
                    subtitle: Text(_countsOf(choice)),
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_chosen),
          child: Text(l10n.diveLog_sources_menu_setPrimary),
        ),
      ],
    );
  }
}
