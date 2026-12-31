import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/fuzzy_match.dart'
    show foldForSearch, normalize;
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_choices.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_group_tile.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';
import 'package:submersion/shared/widgets/forms/autocomplete_options_list.dart';

const kRefineBuddyFieldKey = ValueKey('refine-buddy-name');
const kRefineSpeciesFieldKey = ValueKey('refine-species-search');
const kRefineNoBuddySwitchKey = ValueKey('refine-no-buddy');
const kRefineRoleNotSetChipKey = ValueKey('refine-my-role-not-set');
const kRefineRoleAllChipKey = ValueKey('refine-my-role-all');

/// The My role chip for [roleId] (#4409).
ValueKey<String> refineRoleChipKey(String roleId) =>
    ValueKey('refine-my-role-$roleId');

/// The Refine panel's People and life group (#2773): buddy names (several,
/// comma separated, with suggestions), dives with no buddy, the diver's own
/// roles with Not set as one more choice (#3622, #4409), and species
/// sighted.
class RefinePeopleGroup extends ConsumerStatefulWidget {
  const RefinePeopleGroup({
    super.key,
    required this.draft,
    required this.onChanged,
    this.ownerId,
  });

  final DiveFilterState draft;
  final ValueChanged<DiveFilterState> onChanged;

  /// Whose records the group offers, or null for the active diver's; see
  /// [RefineChoices].
  final String? ownerId;

  /// The DiveFilterState fields this group edits (read by the axis guard).
  static const fields = {
    'buddyNameFilter',
    'noBuddyOnly',
    'noRoleOnly',
    'diverRoleIds',
    'speciesIds',
  };

  static int activeCount(DiveFilterState f) => [
    f.buddyNameFilter?.isNotEmpty ?? false,
    f.noBuddyOnly == true,
    f.diverRoleIds.isNotEmpty || f.noRoleOnly == true,
    f.speciesIds.isNotEmpty,
  ].where((active) => active).length;

  static String title(AppLocalizations l10n) => l10n.diveLog_refine_groupPeople;

  @override
  ConsumerState<RefinePeopleGroup> createState() => _RefinePeopleGroupState();
}

class _RefinePeopleGroupState extends ConsumerState<RefinePeopleGroup> {
  late final _buddy = TextEditingController(
    text: widget.draft.buddyNameFilter ?? '',
  );
  final _buddyFocus = FocusNode();
  final _species = TextEditingController();
  final _speciesFocus = FocusNode();

  @override
  void dispose() {
    _buddy.dispose();
    _buddyFocus.dispose();
    _species.dispose();
    _speciesFocus.dispose();
    super.dispose();
  }

  /// A buddy name filter, which turns "no buddy" off: a dive either has a
  /// buddy to search for, or has none.
  void _setBuddyNames(String text) => widget.onChanged(
    widget.draft.copyWith(
      buddyNameFilter: text,
      clearBuddyNameFilter: text.isEmpty,
      clearNoBuddyOnly: text.isNotEmpty,
    ),
  );

  Iterable<String> _buddyOptions(String text, List<String> names) {
    if (text.isEmpty) return const [];
    final parts = text.split(',').map((e) => e.trim()).toList();
    final chosen = {
      for (final p in parts.take(parts.length - 1)) p.toLowerCase(),
    };
    final open = [
      for (final n in names)
        if (!chosen.contains(n.toLowerCase())) n,
    ];
    final last = foldForSearch(parts.last);
    if (last.isEmpty) return open;
    return open.where((n) => foldForSearch(n).contains(last));
  }

  /// The eight closest of [species] to what the diver typed: the name in
  /// full first, then names it starts, then the rest, and in each a group of
  /// animals (issue #5692) before the species. The catalogue's own order
  /// would put the group Turtle behind every turtle, past the eighth.
  static Iterable<Species> _speciesOptions(
    String text,
    Iterable<Species> species,
    AppLocalizations l10n,
  ) {
    final needle = normalize(text);
    if (needle.isEmpty) return const [];
    final ranked = List.generate(6, (_) => <Species>[]);
    for (final s in species) {
      final names = [
        normalize(s.localizedCommonName(l10n)),
        normalize(s.commonName),
        normalize(s.scientificName ?? ''),
      ];
      final closeness = names.contains(needle)
          ? 0
          : names.any((n) => n.startsWith(needle))
          ? 1
          : names.any((n) => n.contains(needle))
          ? 2
          : null;
      if (closeness == null) continue;
      ranked[closeness * 2 + (s.isGroup ? 0 : 1)].add(s);
    }
    return ranked.expand((s) => s).take(8);
  }

  void _pickBuddy(String selection) {
    // From the draft, not the controller: RawAutocomplete has already
    // replaced the field's text with the selection before this runs, which
    // would drop every name typed before the comma.
    final parts = (widget.draft.buddyNameFilter ?? '').split(',')..removeLast();
    final prefix = parts.join(',').trim();
    final next = prefix.isEmpty ? selection : '$prefix, $selection';
    _buddy.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _setBuddyNames(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final d = widget.draft;
    final buddyNames =
        ref
            .watch(refineBuddies(widget.ownerId))
            .valueOrNull
            ?.map((b) => b.name)
            .toSet()
            .toList() ??
        const <String>[];
    final allSpecies =
        ref.watch(allSpeciesProvider).valueOrNull ?? const <Species>[];
    final speciesById = {for (final s in allSpecies) s.id: s};
    // `value`, not `valueOrNull`: a diver change reloads the list, and the
    // role chips stay until the new one lands.
    final allRoles =
        ref.watch(refineDiveRoles(widget.ownerId)).value ?? const <DiveRole>[];
    final knownRoleIds = {for (final r in allRoles) r.id};
    // A picked role the list no longer holds keeps a chip, so it can be
    // turned off. A role that describes someone else (Other Diver, #5361)
    // is no choice for the diver's own role unless already picked.
    final roles = [
      for (final r in allRoles)
        if (!DiveRole.othersOnlyIds.contains(r.id) ||
            d.diverRoleIds.contains(r.id))
          r,
      for (final id in d.diverRoleIds)
        if (!knownRoleIds.contains(id)) DiveRole.synthetic(id),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RefineSubLabel(l10n.diveLog_filter_sectionBuddy),
        RawAutocomplete<String>(
          textEditingController: _buddy,
          focusNode: _buddyFocus,
          optionsBuilder: (value) => _buddyOptions(value.text, buddyNames),
          onSelected: _pickBuddy,
          fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
              TextField(
                key: kRefineBuddyFieldKey,
                controller: controller,
                focusNode: focusNode,
                decoration: InputDecoration(
                  labelText: l10n.diveLog_filter_buddyName,
                  hintText: l10n.diveLog_filter_buddyHint,
                  prefixIcon: const Icon(Icons.person),
                ),
                onChanged: _setBuddyNames,
                // Commits the highlighted suggestion when the list is open.
                onSubmitted: (_) => onSubmitted(),
              ),
          optionsViewBuilder: (context, onSelected, options) =>
              AutocompleteOptionsList<String>(
                options: options,
                onSelected: onSelected,
                labelFor: (option) => option,
              ),
        ),
        SwitchListTile(
          key: kRefineNoBuddySwitchKey,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.diveLog_filter_noBuddyOnly),
          subtitle: Text(l10n.diveLog_filter_showOnlyNoBuddy),
          secondary: const Icon(Icons.person_off),
          value: d.noBuddyOnly ?? false,
          onChanged: (v) {
            if (v) _buddy.clear();
            widget.onChanged(
              d.copyWith(
                noBuddyOnly: v ? true : null,
                clearNoBuddyOnly: !v,
                clearBuddyNameFilter: v,
              ),
            );
          },
        ),
        RefineSubLabel(l10n.diveLog_filter_sectionMyRole),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            // Not set counts too: All means the row does not filter.
            AllFilterChip(
              key: kRefineRoleAllChipKey,
              selected: d.diverRoleIds.isEmpty && d.noRoleOnly != true,
              onClear: () => widget.onChanged(
                d.copyWith(diverRoleIds: const [], clearNoRoleOnly: true),
              ),
            ),
            for (final role in roles)
              FilterChip(
                key: refineRoleChipKey(role.id),
                label: Text(role.localizedName(l10n)),
                selected: d.diverRoleIds.contains(role.id),
                onSelected: (selected) => widget.onChanged(
                  d.copyWith(
                    diverRoleIds: selected
                        ? [...d.diverRoleIds, role.id]
                        : [
                            for (final id in d.diverRoleIds)
                              if (id != role.id) id,
                          ],
                  ),
                ),
              ),
            FilterChip(
              key: kRefineRoleNotSetChipKey,
              label: Text(l10n.diveLog_filter_myRoleNotSet),
              selected: d.noRoleOnly ?? false,
              onSelected: (selected) => widget.onChanged(
                d.copyWith(
                  noRoleOnly: selected ? true : null,
                  clearNoRoleOnly: !selected,
                ),
              ),
            ),
          ],
        ),
        RefineSubLabel(l10n.diveLog_filter_sectionSpecies),
        if (d.speciesIds.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final id in d.speciesIds)
                InputChip(
                  label: Text(
                    speciesById[id]?.localizedCommonName(l10n) ??
                        l10n.diveLog_filterChip_speciesCount(1),
                  ),
                  onDeleted: () => widget.onChanged(
                    d.copyWith(
                      speciesIds: [
                        for (final s in d.speciesIds)
                          if (s != id) s,
                      ],
                    ),
                  ),
                ),
            ],
          ),
        Autocomplete<Species>(
          textEditingController: _species,
          focusNode: _speciesFocus,
          displayStringForOption: (s) => s.localizedCommonName(l10n),
          optionsBuilder: (value) => _speciesOptions(
            value.text,
            allSpecies.where((s) => !d.speciesIds.contains(s.id)),
            l10n,
          ),
          onSelected: (s) {
            widget.onChanged(d.copyWith(speciesIds: [...d.speciesIds, s.id]));
            _species.clear();
          },
          fieldViewBuilder: (context, controller, focusNode, _) => TextField(
            key: kRefineSpeciesFieldKey,
            controller: controller,
            focusNode: focusNode,
            decoration: InputDecoration(
              hintText: l10n.diveLog_filter_speciesSearchHint,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
      ],
    );
  }
}
