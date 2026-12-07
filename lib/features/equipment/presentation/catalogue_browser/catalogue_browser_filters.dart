import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_browse.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const String _sortByName = '__name';
const String _sortDirection = '__ascending';

/// The browser's controls: words, then type, maker and sort on one line.
/// Every change hands a new query to [onChanged].
class CatalogueBrowserFilters extends StatelessWidget {
  const CatalogueBrowserFilters({
    super.key,
    required this.catalogue,
    required this.query,
    required this.search,
    required this.onChanged,
    this.typeLocked = false,
  });

  final EquipmentCatalogue catalogue;
  final CatalogueBrowseQuery query;
  final TextEditingController search;
  final ValueChanged<CatalogueBrowseQuery> onChanged;

  /// An existing item picks within its own type only.
  final bool typeLocked;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A locked type the catalogue has no models of is still listed, so
    // the field can show it.
    final counts = {
      ...catalogue.typeCounts,
      if (typeLocked && !catalogue.typeCounts.containsKey(query.type))
        query.type: 0,
    };
    final makers = catalogue.manufacturers(query.type);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s8,
      ),
      child: Column(
        children: [
          TextField(
            key: const ValueKey('catalogue-search'),
            controller: search,
            decoration: InputDecoration(
              hintText: l10n.equipment_catalogueBrowser_searchHint,
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (words) => onChanged(query.copyWith(words: words)),
          ),
          const SizedBox(height: Spacing.s8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<EquipmentType>(
                  key: const ValueKey('catalogue-type'),
                  initialValue: query.type,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.equipment_catalogueBrowser_typeLabel,
                  ),
                  items: [
                    for (final MapEntry(key: type, value: count)
                        in counts.entries)
                      DropdownMenuItem(
                        value: type,
                        child: Text(
                          l10n.equipment_catalogueBrowser_typeOption(
                            type.localizedName(l10n),
                            count,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: typeLocked
                      ? null
                      : (type) {
                          if (type == null || type == query.type) return;
                          onChanged(
                            CatalogueBrowseQuery(
                              type: type,
                              words: query.words,
                            ),
                          );
                        },
                ),
              ),
              const SizedBox(width: Spacing.s8),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  // Rebuilt for each type, whose makers differ.
                  key: ValueKey('catalogue-maker-${query.type.name}'),
                  initialValue: makers.contains(query.maker)
                      ? query.maker
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.equipment_catalogueBrowser_makerLabel,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.equipment_catalogueBrowser_makerAny),
                    ),
                    for (final maker in makers)
                      DropdownMenuItem(
                        value: maker,
                        child: Text(maker, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (maker) => onChanged(
                    maker == null
                        ? query.copyWith(clearMaker: true)
                        : query.copyWith(maker: maker),
                  ),
                ),
              ),
              _SortMenu(
                catalogue: catalogue,
                query: query,
                onChanged: onChanged,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({
    required this.catalogue,
    required this.query,
    required this.onChanged,
  });

  final EquipmentCatalogue catalogue;
  final CatalogueBrowseQuery query;
  final ValueChanged<CatalogueBrowseQuery> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final defs = catalogueSortDefs(catalogue, query.type);
    return PopupMenuButton<String>(
      key: const ValueKey('catalogue-sort'),
      icon: const Icon(Icons.sort),
      tooltip: l10n.equipment_catalogueBrowser_sort,
      onSelected: (value) => onChanged(switch (value) {
        _sortByName => query.copyWith(clearSortKey: true),
        _sortDirection => query.copyWith(ascending: !query.ascending),
        _ => query.copyWith(sortKey: value),
      }),
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: _sortByName,
          checked: query.sortKey == null,
          child: Text(l10n.equipment_catalogueBrowser_sortByName),
        ),
        for (final def in defs)
          CheckedPopupMenuItem(
            value: def.key,
            checked: query.sortKey == def.key,
            child: Text(attributeLabel(l10n, def.key)),
          ),
        if (query.sortKey != null) ...[
          const PopupMenuDivider(),
          CheckedPopupMenuItem(
            value: _sortDirection,
            checked: query.ascending,
            child: Text(l10n.equipment_catalogueBrowser_sortLowToHigh),
          ),
        ],
      ],
    );
  }
}
