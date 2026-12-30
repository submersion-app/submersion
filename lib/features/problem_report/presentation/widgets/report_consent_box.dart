import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// One thing the diver has to agree to before anything is sent.
class ReportConsentBox extends StatelessWidget {
  const ReportConsentBox({
    super.key,
    required this.text,
    required this.value,
    required this.isMissing,
    required this.onChanged,
  });

  final String text;
  final bool value;

  /// Whether a send was refused because this box is not ticked.
  final bool isMissing;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      title: Text(text),
      subtitle: isMissing && !value
          ? Semantics(
              liveRegion: true,
              child: Text(
                context.l10n.problemReport_consentNeeded,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            )
          : null,
      onChanged: (agreed) => onChanged(agreed ?? false),
    );
  }
}
