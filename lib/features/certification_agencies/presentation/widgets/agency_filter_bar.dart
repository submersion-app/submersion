import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certifications/presentation/certification_agency_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The agency search field and group chips (issue #1648), shared by the
/// agency picker sheet and Settings > Manage > Certification Agencies. A
/// null [group] is the All chip.
class AgencyFilterBar extends StatelessWidget {
  const AgencyFilterBar({
    super.key,
    required this.group,
    required this.onQuery,
    required this.onGroup,
    this.autofocus = false,
  });

  final AgencyGroup? group;
  final ValueChanged<String> onQuery;
  final ValueChanged<AgencyGroup?> onGroup;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget chip(AgencyGroup? g, String label) => Padding(
      padding: const EdgeInsets.only(right: Spacing.s8),
      child: ChoiceChip(
        key: ValueKey('agency-picker-group-${g?.name ?? 'all'}'),
        label: Text(label),
        selected: group == g,
        onSelected: (_) => onGroup(g),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: TextField(
            key: const ValueKey('agency-picker-search'),
            autofocus: autofocus,
            decoration: InputDecoration(
              hintText: l10n.certificationAgencies_picker_search,
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: onQuery,
          ),
        ),
        const SizedBox(height: Spacing.s8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: Row(
            children: [
              chip(null, l10n.certificationAgencies_group_all),
              for (final g in AgencyGroup.values)
                chip(g, g.localizedName(l10n)),
            ],
          ),
        ),
      ],
    );
  }
}
