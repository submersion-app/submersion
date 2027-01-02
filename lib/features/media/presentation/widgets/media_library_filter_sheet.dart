import 'package:flutter/material.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_smart_album.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/media_source_labels.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_smart_album_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_attachment_filter_section.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_filter_labels.dart';
import 'package:submersion/features/media/presentation/widgets/people_filter/media_people_filter_picker.dart';
import 'package:submersion/features/media/presentation/widgets/people_filter/media_people_selection.dart';
import 'package:submersion/features/media/presentation/widgets/people_filter/media_people_summary.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';

/// Opens the library filter sheet. Returns when it closes; the sheet writes
/// [mediaLibraryFilterProvider] itself on Apply.
Future<void> showMediaLibraryFilterSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const MediaLibraryFilterSheet(),
  );
}

/// Draft-then-Apply filter editor for the media library, following the
/// SiteFilterSheet pattern: local state previews the change and nothing
/// reaches the provider until Apply.
///
/// Owns the media type, site, trip, species, tag (issue #1970), people,
/// date range and source facets, and the missing files health facet. The
/// source is also set by the Sources section's "browse this source"; the
/// sheet shows it all the same, so the filter badge is never lit by a facet
/// the sheet cannot show or clear (issue #4149).
class MediaLibraryFilterSheet extends ConsumerStatefulWidget {
  const MediaLibraryFilterSheet({super.key});

  @override
  ConsumerState<MediaLibraryFilterSheet> createState() =>
      _MediaLibraryFilterSheetState();
}

class _MediaLibraryFilterSheetState
    extends ConsumerState<MediaLibraryFilterSheet> {
  MediaType? _mediaType;
  String? _siteId;
  String? _tripId;
  String? _speciesId;
  bool _noSpecies = false;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _missingOnly = false;
  MediaSourceType? _sourceType;
  Set<String> _tagIds = const {};
  MediaPeopleSelection _people = MediaPeopleSelection.none;
  bool _notPlacedInDive = false;
  Set<MediaAttachmentKind> _attachedTo = const {};

  @override
  void initState() {
    super.initState();
    final filter = ref.read(mediaLibraryFilterProvider);
    _mediaType = filter.mediaType;
    _siteId = filter.siteId;
    _tripId = filter.tripId;
    _speciesId = filter.speciesId;
    _noSpecies = filter.noSpecies;
    _fromDate = filter.fromDate;
    _toDate = filter.toDate;
    _missingOnly = filter.health == MediaHealthFilter.missing;
    _sourceType = filter.sourceType;
    _tagIds = filter.tagIds;
    _people = _peopleOf(filter);
    _notPlacedInDive = filter.notPlacedInDive;
    _attachedTo = filter.attachedTo;
  }

  void _clearAll() {
    setState(() {
      _mediaType = null;
      _siteId = null;
      _tripId = null;
      _speciesId = null;
      _noSpecies = false;
      _fromDate = null;
      _toDate = null;
      _missingOnly = false;
      _sourceType = null;
      _tagIds = const {};
      _people = MediaPeopleSelection.none;
      _notPlacedInDive = false;
      _attachedTo = const {};
    });
  }

  /// Commits the draft ONTO THE LIVE FILTER, not onto a fresh one, so a
  /// facet the sheet has no row for (the dive) survives Apply rather than
  /// quietly widening the library.
  void _apply() {
    final notifier = ref.read(mediaLibraryFilterProvider.notifier);
    notifier.state = notifier.state.copyWith(
      mediaType: _mediaType,
      siteId: _siteId,
      tripId: _tripId,
      speciesId: _speciesId,
      noSpecies: _noSpecies,
      fromDate: _fromDate,
      toDate: _toDate,
      health: _missingOnly ? MediaHealthFilter.missing : null,
      sourceType: _sourceType,
      tagIds: _tagIds,
      buddyIds: _people.buddyIds,
      includeMe: _people.includeMe,
      noPeople: _people.noPeople,
      notPlacedInDive: _notPlacedInDive,
      attachedTo: _attachedTo,
    );
    Navigator.of(context).pop();
  }

  Future<void> _pickFromList({
    required List<(String id, String label)> options,
    required void Function(String? id) onPicked,
    required String anyLabel,
    String? noneLabel,
    VoidCallback? onPickedNone,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(anyLabel),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onPicked(null);
              },
            ),
            if (noneLabel != null)
              ListTile(
                title: Text(noneLabel),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onPickedNone?.call();
                },
              ),
            for (final (id, label) in options)
              ListTile(
                title: Text(label),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onPicked(id);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final range = await showAppDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 1),
    );
    if (range == null) return;
    setState(() {
      _fromDate = range.start;
      // Extend to end-of-day so a single-day range includes its media.
      _toDate = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
        23,
        59,
        59,
        999,
      );
    });
  }

  /// Media tags (issue #1970), any-of. Offers every media tag plus any tag
  /// already selected, so a filter on a tag that has since lost its media
  /// scope is still clearable from here.
  Widget _buildTagSection() {
    final tags = (ref.watch(tagsProvider).value ?? const <Tag>[])
        .where((t) => t.appliesTo(TagScope.media) || _tagIds.contains(t.id))
        .toList();
    // A held tag that has since gone still needs the row, so All can clear it.
    if (tags.isEmpty && _tagIds.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.media_library_filter_tags,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AllFilterChip(
                key: const ValueKey('media_filter_tag_all'),
                selected: _tagIds.isEmpty,
                onClear: () => setState(() => _tagIds = {}),
              ),
              for (final tag in tags)
                FilterChip(
                  key: ValueKey('media_filter_tag_${tag.id}'),
                  avatar: CircleAvatar(backgroundColor: tag.color, radius: 6),
                  label: Text(tag.name),
                  selected: _tagIds.contains(tag.id),
                  onSelected: (selected) => setState(() {
                    _tagIds = selected
                        ? {..._tagIds, tag.id}
                        : _tagIds.where((id) => id != tag.id).toSet();
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static MediaPeopleSelection _peopleOf(MediaLibraryFilter filter) =>
      MediaPeopleSelection(
        noPeople: filter.noPeople,
        includeMe: filter.includeMe,
        buddyIds: filter.buddyIds,
      );

  /// People tagged on media (issue #1745) and "No one tagged" (issue #4148),
  /// as one row like Site and Trip: a diver may have hundreds of tagged
  /// buddies, so they are picked in a searchable list rather than drawn here.
  Widget _buildPeopleRow() {
    final l10n = context.l10n;
    return ListTile(
      key: const ValueKey('media_filter_people'),
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.media_people_filterSection),
      subtitle: Text(
        mediaPeopleSummary(l10n, _people, ref.watch(allBuddiesProvider).value),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_people.isEmpty)
            IconButton(
              key: const ValueKey('media_filter_people_clear'),
              icon: const Icon(Icons.clear),
              tooltip: l10n.media_library_filter_peopleClear,
              onPressed: () =>
                  setState(() => _people = MediaPeopleSelection.none),
            ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () async {
        final picked = await showMediaPeopleFilterPicker(
          context,
          initial: _people,
        );
        if (picked != null && mounted) setState(() => _people = picked);
      },
    );
  }

  Future<void> _loadAlbum() async {
    final albums = ref.read(mediaSmartAlbumsProvider).value ?? const [];
    if (albums.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final album in albums)
              ListTile(
                title: Text(album.name),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  tooltip: context.l10n.media_smartAlbum_delete,
                  onPressed: () async {
                    // Asked over the list, so Cancel leaves the diver in it.
                    if (!await _confirmDeleteAlbum(album)) return;
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                    await _deleteAlbum(album.id);
                  },
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  setState(() {
                    _mediaType = album.filter.mediaType;
                    _siteId = album.filter.siteId;
                    _tripId = album.filter.tripId;
                    _speciesId = album.filter.speciesId;
                    _noSpecies = album.filter.noSpecies;
                    _fromDate = album.filter.fromDate;
                    _toDate = album.filter.toDate;
                    _missingOnly =
                        album.filter.health == MediaHealthFilter.missing;
                    _sourceType = album.filter.sourceType;
                    _tagIds = album.filter.tagIds;
                    _people = _peopleOf(album.filter);
                    _notPlacedInDive = album.filter.notPlacedInDive;
                    _attachedTo = album.filter.attachedTo;
                  });
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Asks before an album is deleted, naming it (issue #4527): a saved
  /// filter is configuration, but a delete has no Undo.
  Future<bool> _confirmDeleteAlbum(MediaSmartAlbum album) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('smart_album_delete_confirm'),
        title: Text(l10n.media_smartAlbum_deleteConfirmTitle(album.name)),
        content: Text(l10n.media_smartAlbum_deleteConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(l10n.common_action_delete),
          ),
        ],
      ),
    );
    return confirmed == true && mounted;
  }

  /// Awaited rather than fired and forgotten: an unawaited repository call
  /// turns a failed delete into an uncaught async error and leaves the album
  /// on screen with no explanation for why it came back.
  Future<void> _deleteAlbum(String id) async {
    try {
      await ref.read(mediaSmartAlbumRepositoryProvider).delete(id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.media_smartAlbum_deleteFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final sites = ref.watch(sitesProvider).value ?? const [];
    final trips = ref.watch(allTripsProvider).value ?? const [];
    final availableSpeciesIds =
        ref.watch(mediaLibrarySpeciesOptionsProvider).value ?? const <String>[];
    final speciesOptions = [
      for (final s in ref.watch(allSpeciesProvider).value ?? const <Species>[])
        if (availableSpeciesIds.contains(s.id) || s.id == _speciesId)
          (s.id, s.localizedCommonName(l10n)),
    ]..sort((a, b) => compareTextForSort(a.$2, b.$2));
    final albums = ref.watch(mediaSmartAlbumsProvider).value ?? const [];
    final missingCount = ref.watch(missingCountProvider).value ?? 0;
    final units = ref.watch(unitFormatterProvider);

    final siteName = _siteId == null
        ? null
        : sites.where((s) => s.id == _siteId).firstOrNull?.name;
    final tripName = _tripId == null
        ? null
        : trips.where((t) => t.id == _tripId).firstOrNull?.name;
    // Sources holding media, as the Sources section lists them, plus the
    // drafted one even after it has emptied out, so it can still be read
    // and cleared here.
    final sourceCounts = ref.watch(sourceCountsProvider).value ?? const {};
    final sourceOptions = [
      for (final type in MediaSourceType.values)
        if (sourceCounts.containsKey(type) || type == _sourceType)
          (type.name, mediaSourceLabel(context, type)),
    ];
    final speciesName = _noSpecies
        ? l10n.media_library_filter_noneSpecies
        : _speciesId == null
        ? null
        : speciesOptions.where((s) => s.$1 == _speciesId).firstOrNull?.$2;
    // "Any", not "All": these read as "Site: Any", and reusing the type
    // chip's "All" both reads wrong and puts four identical labels in one
    // sheet.
    final anyLabel = l10n.media_library_filter_any;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          // Transparent Material so the ListTiles inside paint their ink and
          // background above this decorated container (Flutter 3.44 asserts
          // on a ListTile whose nearest decorated ancestor precedes its
          // Material).
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.media_library_filter_title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      TextButton(
                        onPressed: _clearAll,
                        child: Text(l10n.diveSites_filter_clearAll),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      if (albums.isNotEmpty)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.bookmarks_outlined),
                          title: Text(l10n.media_smartAlbum_load),
                          onTap: _loadAlbum,
                        ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.enum_sortField_type,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text(l10n.media_library_filter_all),
                            selected: _mediaType == null,
                            onSelected: (_) =>
                                setState(() => _mediaType = null),
                          ),
                          ChoiceChip(
                            label: Text(l10n.media_library_filter_photos),
                            selected: _mediaType == MediaType.photo,
                            onSelected: (_) =>
                                setState(() => _mediaType = MediaType.photo),
                          ),
                          ChoiceChip(
                            label: Text(l10n.media_library_filter_videos),
                            selected: _mediaType == MediaType.video,
                            onSelected: (_) =>
                                setState(() => _mediaType = MediaType.video),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      MediaLibraryAttachmentFilterSection(
                        selected: _attachedTo,
                        onChanged: (next) => setState(() => _attachedTo = next),
                      ),
                      const Divider(height: 32),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.media_library_filter_site),
                        subtitle: Text(siteName ?? anyLabel),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _pickFromList(
                          options: [for (final s in sites) (s.id, s.name)],
                          onPicked: (id) => setState(() => _siteId = id),
                          anyLabel: anyLabel,
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.media_library_filter_trip),
                        subtitle: Text(tripName ?? anyLabel),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _pickFromList(
                          options: [for (final t in trips) (t.id, t.name)],
                          onPicked: (id) => setState(() => _tripId = id),
                          anyLabel: anyLabel,
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.media_library_filter_species),
                        subtitle: Text(speciesName ?? anyLabel),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _pickFromList(
                          options: speciesOptions,
                          onPicked: (id) => setState(() {
                            _speciesId = id;
                            _noSpecies = false;
                          }),
                          anyLabel: anyLabel,
                          noneLabel: l10n.media_library_filter_noneSpecies,
                          onPickedNone: () => setState(() {
                            _speciesId = null;
                            _noSpecies = true;
                          }),
                        ),
                      ),
                      _buildPeopleRow(),
                      _buildTagSection(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.media_library_filter_source),
                        subtitle: Text(
                          _sourceType == null
                              ? anyLabel
                              : mediaSourceLabel(context, _sourceType!),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _pickFromList(
                          options: sourceOptions,
                          onPicked: (name) => setState(
                            () => _sourceType = name == null
                                ? null
                                : MediaSourceType.values.byName(name),
                          ),
                          anyLabel: anyLabel,
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.media_library_filter_dates),
                        subtitle: Text(
                          _fromDate == null && _toDate == null
                              ? anyLabel
                              : formatFilterDateRange(
                                  units,
                                  _fromDate,
                                  _toDate,
                                ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickDates,
                      ),
                      const Divider(height: 32),
                      // The one health facet: rows whose backing file is
                      // gone. The count in the title is what used to be the
                      // Missing section's sidebar badge.
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.warning_amber_outlined),
                        title: Text(
                          missingCount == 0
                              ? l10n.media_library_filter_missing
                              : l10n.media_library_filter_missingCount(
                                  missingCount,
                                ),
                        ),
                        value: _missingOnly,
                        onChanged: (on) => setState(() => _missingOnly = on),
                      ),
                      // Dive items with no time in their dive (issue #4148),
                      // the ones the profile chart draws no marker for.
                      SwitchListTile(
                        key: const ValueKey('media_filter_not_placed'),
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.schedule_outlined),
                        title: Text(l10n.media_library_filter_notPlacedInDive),
                        value: _notPlacedInDive,
                        onChanged: (on) =>
                            setState(() => _notPlacedInDive = on),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _apply,
                        child: Text(l10n.media_library_filter_apply),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
