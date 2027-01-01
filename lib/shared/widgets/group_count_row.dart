import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// A row that opens a group of things, with how many it holds: a country
/// of the site catalogue, one of its regions, a country's lakes.
class GroupCountRow extends ConsumerWidget {
  const GroupCountRow({
    super.key,
    required this.label,
    required this.count,
    required this.onTap,
    this.flagCode,
    this.showsFlags = true,
    this.summary,
  });

  final String label;
  final int count;
  final VoidCallback onTap;

  /// The country whose flag leads the row, where the diver shows flags.
  final String? flagCode;

  /// False for rows that are not countries: no room is kept for a flag.
  final bool showsFlags;

  /// A line under the label.
  final String? summary;

  /// As wide as an icon, so a row with no flag lines up with the others.
  static const double _leadingWidth = Spacing.s24;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final flags = showsFlags && ref.watch(FlagSection.sites.switchProvider);
    final flag = flagCode == null
        ? null
        : shownFlagCode(
            ref,
            section: FlagSection.sites,
            country: null,
            code: flagCode,
          );
    return ListTile(
      leading: !flags
          ? null
          : SizedBox(
              width: _leadingWidth,
              child: Center(
                child: flag == null
                    ? Icon(
                        Icons.public,
                        color: theme.colorScheme.onSurfaceVariant,
                      )
                    : CountryFlag(code: flag),
              ),
            ),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: summary == null ? null : Text(summary!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            localeNumberFormat().format(count),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: Spacing.s8),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}
