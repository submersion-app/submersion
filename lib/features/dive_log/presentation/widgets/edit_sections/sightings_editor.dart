import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/apply_edited_sighting.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/confirm_sighting_species_change.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/edit_sighting_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/site_species_suggestion_chips.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/site_species_suggestions.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_color.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_icon.dart';
import 'package:submersion/features/marine_life/presentation/widgets/sighting_amount_badge.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _uuid = Uuid();

/// A dive's sightings: a row per species with its amount (tap to edit, or
/// remove), Add (the species picker) and, given [siteId], the species the
/// diver has seen or expects there.
///
/// The dive form, bulk edit and the dive page's Sightings card all use it
/// (issue #4527, plan 6). It holds nothing: every change is handed to
/// [onChanged] as the whole new list. A sighting added here carries a fresh
/// id, which no stored sighting has.
class SightingsEditor extends StatefulWidget {
  const SightingsEditor({
    super.key,
    required this.sightings,
    required this.onChanged,
    this.diveId = '',
    this.siteId,
    this.siteName,
    this.excludeDiveId,
    this.showTitle = true,
    this.time,
  });

  final List<Sighting> sightings;
  final ValueChanged<List<Sighting>> onChanged;

  /// The dive the sightings are for ('' for a dive not yet written).
  final String diveId;

  /// The dive's site, for its suggestions. Null shows none, as for bulk
  /// edit, whose dives may be at different sites.
  final String? siteId;
  final String? siteName;

  /// The dive left out of the site's sightings, so it does not suggest what
  /// it already holds.
  final String? excludeDiveId;

  /// Whether it draws its own title: a card shows the title in its header.
  final bool showTitle;

  /// Where a sighting's time can be set (issue #5092). Null, as for bulk
  /// edit, leaves the time out of the edit sheet.
  final SightingTimeContext? time;

  @override
  State<SightingsEditor> createState() => _SightingsEditorState();
}

class _SightingsEditorState extends State<SightingsEditor> {
  // The widget's current values: a sheet opened earlier reads them at Save,
  // after a refresh may have replaced the list.
  List<Sighting> get sightings => widget.sightings;
  ValueChanged<List<Sighting>> get onChanged => widget.onChanged;
  String get diveId => widget.diveId;
  String? get siteId => widget.siteId;
  String? get siteName => widget.siteName;
  String? get excludeDiveId => widget.excludeDiveId;
  bool get showTitle => widget.showTitle;
  SightingTimeContext? get time => widget.time;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final addButton = TextButton.icon(
      onPressed: () => _showSpeciesPicker(context),
      icon: const Icon(Icons.add, size: 18),
      label: Text(l10n.diveLog_edit_add),
    );
    final site = siteId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: showTitle
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.end,
          children: [
            if (showTitle)
              Text(
                l10n.diveLog_edit_section_marineLife,
                style: theme.textTheme.titleMedium,
              ),
            addButton,
          ],
        ),
        if (sightings.isEmpty) ...[
          const SizedBox(height: 8),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Icon(
                    Icons.water,
                    size: 48,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.diveLog_edit_noMarineLife,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.diveLog_edit_marineLifeHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          const Divider(),
          // Read by the names shown (issue #656); each row keeps its index
          // in [sightings], which the edits address.
          for (final (index, sighting) in groupsLast(
            inSpeciesNameOrder(
              sightings.indexed,
              l10n,
              idOf: (e) => e.$2.speciesId,
              nameOf: (e) => e.$2.speciesName,
              groupOf: (e) => (e.$2.diveId, e.$2.speciesCategory),
            ),
            isGroup: (e) => e.$2.isGroup,
            runOf: (e) => e.$2.diveId,
          ))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: colorForSpeciesCategory(
                  sighting.speciesCategory,
                  theme.brightness,
                ),
                child: Icon(
                  iconForSpeciesCategory(
                    sighting.speciesCategory ?? SpeciesCategory.other,
                  ),
                  color: Colors.white,
                  size: 20,
                ),
              ),
              title: Text(
                localizedSpeciesName(
                  l10n,
                  sighting.speciesId,
                  sighting.speciesName,
                ),
              ),
              subtitle: sighting.notes.isNotEmpty
                  ? Text(
                      sighting.notes,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SightingAmountBadge(amount: sighting.amount),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: l10n.diveLog_edit_tooltip_removeSighting,
                    onPressed: () => onChanged([...sightings]..removeAt(index)),
                  ),
                ],
              ),
              onTap: () => _editSighting(context, index),
            ),
        ],
        if (site != null)
          SiteSpeciesSuggestionChips(
            // A new site starts collapsed rather than inheriting "Show all".
            key: ValueKey(site),
            siteId: site,
            siteName: siteName ?? '',
            excludeDiveId: excludeDiveId,
            loggedSpeciesIds: {for (final s in sightings) s.speciesId},
            onAdd: _addSuggested,
          ),
      ],
    );
  }

  /// A suggestion chip's tap (issue #4383): the species goes on as Seen with
  /// no notes, as the picker's default does (#4337), and its row then edits
  /// the amount and notes like any other sighting.
  void _addSuggested(SiteSpeciesSuggestion suggestion) {
    onChanged([
      ...sightings,
      Sighting(
        id: _uuid.v4(),
        diveId: diveId,
        speciesId: suggestion.speciesId,
        speciesName: suggestion.speciesName,
        speciesCategory: suggestion.category,
        isGroup: suggestion.isGroup,
        abundance: SightingAbundance.seen,
        notes: '',
      ),
    ]);
  }

  void _showSpeciesPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => SpeciesPickerSheet(
          scrollController: scrollController,
          onSpeciesSelected: (species, amount, notes) {
            onChanged([
              ...sightings,
              Sighting(
                id: _uuid.v4(),
                diveId: diveId,
                speciesId: species.id,
                speciesName: species.commonName,
                speciesCategory: species.category,
                isGroup: species.isGroup,
                abundance: amount.abundance,
                count: amount.count,
                notes: notes,
              ),
            ]);
            Navigator.of(sheetContext).pop();
          },
        ),
      ),
    );
  }

  void _editSighting(BuildContext context, int index) {
    final opened = sightings[index];
    final editedId = opened.id;
    // A Save already under way (its preview loading, or its question open)
    // takes no second one: two would each ask, and each pop the top route.
    var saving = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => EditSightingSheet(
        sighting: opened,
        time: time,
        onSave: (updated) async {
          if (saving) return;
          saving = true;
          try {
            final before = sightings.firstWhere(
              (s) => s.id == editedId,
              orElse: () => opened,
            );
            SightingSpeciesChangePreview? stored;
            var editedStored = false;
            if (updated.speciesId != before.speciesId) {
              stored = await loadSpeciesChangePreview(
                before,
                updated.speciesId,
              );
              // No preview also for a stored row that already has the new
              // species (a change taken back): it is still stored.
              editedStored = stored != null || await isSightingStored(before);
              if (!sheetContext.mounted) return;
              // A new species may merge two sightings or move photo tags
              // with it: ask first (issue #5884). Cancel stays in the sheet.
              if (!await confirmSightingSpeciesChange(
                sheetContext,
                before,
                updated,
                siblings: sightings,
                stored: stored,
                storedLoaded: true,
              )) {
                return;
              }
            }
            if (!sheetContext.mounted) return;
            // The list as it is now, not as it was when the sheet opened.
            onChanged(
              applyEditedSighting(
                sightings,
                updated,
                editedStored: editedStored,
                storedTwinId: stored?.mergesInto?.id,
              ),
            );
            Navigator.of(sheetContext).pop();
          } finally {
            saving = false;
          }
        },
        onDelete: () {
          onChanged([
            for (final s in sightings)
              if (s.id != editedId) s,
          ]);
          Navigator.of(sheetContext).pop();
        },
      ),
    );
  }
}
