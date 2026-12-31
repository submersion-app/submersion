import 'package:flutter/material.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A field label as a passport prints it: in the reader's language, followed
/// by the English when that differs, in capitals.
String passportLabel(
  BuildContext context,
  String Function(AppLocalizations l10n) pick,
) {
  final local = pick(context.l10n);
  final english = pick(lookupAppLocalizations(const Locale('en')));
  return (local == english ? local : '$local / $english').toUpperCase();
}

/// The quiet, spaced capitals of a label on the passport.
TextStyle? passportLabelStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.labelSmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
    letterSpacing: 0.8,
  );
}

/// One printed field: its label above its value.
class PassportField extends StatelessWidget {
  final String label;
  final String value;

  /// The value's style; `titleSmall` when null.
  final TextStyle? style;

  const PassportField({
    super.key,
    required this.label,
    required this.value,
    this.style,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: passportLabelStyle(context)),
        Text(value, style: style ?? Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}
