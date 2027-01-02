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
    final names = distinctSourceNames(
      [for (final choice in widget.choices) choice.source],
      sourceNameLabelsFor(context),
      downloaded: l10n.universalImport_compare_downloaded,
    );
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
                for (final (index, choice) in widget.choices.indexed)
                  RadioListTile<PrimarySourceChoice>(
                    value: choice,
                    title: Text(names[index]),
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
