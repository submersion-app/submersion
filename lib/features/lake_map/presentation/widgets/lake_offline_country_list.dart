import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_country_groups.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/sliver_card.dart';

/// The lakes to download for offline use, grouped by country like the 3D
/// lake list (issue #6007), under a search field.
///
/// Every country starts folded, and the ones the diver opens stay open. A
/// search opens the countries it finds something in, and leaves the stored
/// ones alone. A sliver: only the rows on screen are built.
class LakeOfflineCountryList extends ConsumerStatefulWidget {
  const LakeOfflineCountryList({super.key, required this.waters});

  final List<LakeWater> waters;

  @override
  ConsumerState<LakeOfflineCountryList> createState() =>
      _LakeOfflineCountryListState();
}

class _LakeOfflineCountryListState
    extends ConsumerState<LakeOfflineCountryList> {
  final _search = TextEditingController();

  /// Countries folded among the results of the current search.
  Set<String> _foldedResults = const {};

  /// The groups of [LakeOfflineCountryList.waters] in [_language], kept so a
  /// keystroke does not sort the pack's thousands of lakes again.
  List<LakeCountryGroup>? _groups;
  String? _language;

  bool get _searching => _search.text.trim().isNotEmpty;

  @override
  void didUpdateWidget(LakeOfflineCountryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.waters, widget.waters)) _groups = null;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<LakeCountryGroup> _allGroups(String language) {
    final kept = _groups;
    if (kept != null && _language == language) return kept;
    _language = language;
    return _groups = groupLakesByCountry(
      widget.waters,
      (code) => lakeCountryName(code, language),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = searchLakeGroups(
      _allGroups(Localizations.localeOf(context).languageCode),
      _search.text,
    );
    final stored = ref.watch(lakeOfflineOpenCountriesProvider);
    bool isOpen(String code) =>
        _searching ? !_foldedResults.contains(code) : stored.contains(code);
    final rows = <({LakeCountryGroup group, LakeWater? water})>[
      for (final group in groups) ...[
        (group: group, water: null),
        if (isOpen(group.code))
          for (final water in group.waters) (group: group, water: water),
      ],
    ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _searchField(context)),
        if (rows.isEmpty)
          SliverToBoxAdapter(
            child: ListTile(title: Text(context.l10n.lakeMap_offline_noMatch)),
          )
        else
          SliverCard(
            margin: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            sliver: SliverList.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final (:group, :water) = rows[i];
                return water == null
                    ? _CountryHeader(
                        group: group,
                        isOpen: isOpen(group.code),
                        onTap: () => _toggle(group.code),
                      )
                    : LakeOfflineTile(
                        key: ValueKey('lakeOffline_${group.code}_${water.id}'),
                        water: water,
                      );
              },
            ),
          ),
      ],
    );
  }

  Widget _searchField(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s4,
        Spacing.s16,
        Spacing.s12,
      ),
      child: TextField(
        key: const ValueKey('lakeOfflineSearch'),
        controller: _search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: l10n.lakeMap_offline_searchHint,
          border: const OutlineInputBorder(),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  key: const ValueKey('lakeOfflineClearSearch'),
                  icon: const Icon(Icons.clear),
                  tooltip: l10n.diveLog_listPage_tooltip_clearSearch,
                  onPressed: () {
                    _search.clear();
                    _searchChanged();
                  },
                ),
        ),
        onChanged: (_) => _searchChanged(),
      ),
    );
  }

  void _searchChanged() => setState(() => _foldedResults = const {});

  void _toggle(String code) {
    if (!_searching) {
      ref.read(lakeOfflineOpenCountriesProvider.notifier).toggle(code);
      return;
    }
    setState(() {
      _foldedResults = _foldedResults.contains(code)
          ? _foldedResults.difference({code})
          : {..._foldedResults, code};
    });
  }
}

/// A country's header: its flag and number of lakes and, while folded, how
/// many of them are on the device. A widget of its own, so a download's
/// progress rebuilds no more than the row it changes.
class _CountryHeader extends ConsumerWidget {
  const _CountryHeader({
    required this.group,
    required this.isOpen,
    required this.onTap,
  });

  final LakeCountryGroup group;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final offline = ref.watch(lakeOfflineLakesProvider).value ?? const {};
    final partial = ref.watch(lakePartialDownloadsProvider).value ?? const {};
    final saved = group.waters.where((w) => offline.containsKey(w.id)).length;
    // Running, or stopped and to be resumed or removed: the lakes whose own
    // row shows a progress.
    final unfinished = ref.watch(
      lakeDownloadsProvider.select(
        (running) => group.waters
            .where(
              (w) =>
                  running.containsKey(w.id) ||
                  (partial.containsKey(w.id) && !offline.containsKey(w.id)),
            )
            .length,
      ),
    );
    // Folding must not hide that lakes here take up space.
    final onDevice = [
      if (saved > 0) l10n.lakeMap_offline_savedCount(saved),
      if (unfinished > 0) l10n.lakeMap_offline_unfinishedCount(unfinished),
    ];
    final flag = shownFlagCode(
      ref,
      section: FlagSection.sites,
      country: null,
      code: group.code,
    );
    // Its own Material, for the header's ink (see [SliverCard]).
    return Material(
      type: MaterialType.transparency,
      child: CollapsibleGroupHeader(
        key: ValueKey('lakeOfflineCountry_${group.code}'),
        label: group.name,
        countLabel: l10n.lakeMap_lakes_count(group.waters.length),
        summary: onDevice.isEmpty ? null : onDevice.join(' · '),
        isExpanded: isOpen,
        isHeading: true,
        leading: flag == null ? null : CountryFlag(code: flag),
        onTap: onTap,
      ),
    );
  }
}
