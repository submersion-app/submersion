import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says which currency the file's prices are read in, and lets the diver
/// pick another for this import (issue #6235).
///
/// Shown on the review step only when the file holds prices and does not
/// name their currency.
class ImportCurrencyNotice extends ConsumerWidget {
  const ImportCurrencyNotice({
    super.key,
    required this.currency,
    required this.onChanged,
  });

  /// The ISO 4217 code the prices are imported in.
  final String currency;

  /// Called with the code picked for this import.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s4,
      ),
      child: Row(
        children: [
          Icon(
            Icons.payments_outlined,
            size: 20,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              l10n.universalImport_priceCurrency_notice(currency),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: Spacing.s8),
          TextButton(
            key: const Key('import_price_currency_change'),
            onPressed: () async {
              final choice = await showCurrencyPicker(
                context,
                title: l10n.universalImport_priceCurrency_pickerTitle,
                current: currency,
                preferred: ref.read(preferredCurrencyCodesProvider),
              );
              if (choice?.code case final code?) onChanged(code);
            },
            child: Text(l10n.universalImport_priceCurrency_change),
          ),
        ],
      ),
    );
  }
}
