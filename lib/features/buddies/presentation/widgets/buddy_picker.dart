import 'dart:async';

import 'package:flutter/material.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/buddies/presentation/buddy_certification_l10n.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_list_display.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart'
    show BuddyWithDiveCount;
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_new_sitting.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/services/buddy_picker_sections.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker_rows.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker_section_header.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dive_roles/presentation/widgets/dive_role_selector_sheet.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/widgets/dive_owner_avatar.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';

/// Widget for selecting buddies for a dive
class BuddyPicker extends ConsumerWidget {
  final String? diveId;
  final List<BuddyWithRole> selectedBuddies;
  final ValueChanged<List<BuddyWithRole>> onChanged;

  /// The active diver's own role ids (#547, several since #1221). The pinned
  /// Me chip renders only when [onDiverRoleChanged] is provided (bulk-edit
  /// surfaces pass null).
  final List<String> diverRoleIds;
  final ValueChanged<List<String>>? onDiverRoleChanged;

  /// Roles offered even when hidden from the pickers (issue #401): the ones
  /// the dive had when the editor opened.
  final Set<String> keepRoleIds;

  /// The dive's owner (`Dive.diverId`), whose photo and name the Me chip
  /// shows (#4458). Null for a new dive or one with no owner, which shows the
  /// active diver.
  final String? diveOwnerId;

  /// The dive's centre: the picker lists the people of its buddy groups
  /// first (issue #5814). Null leaves the picker as it always was.
  final String? diveCenterId;

  const BuddyPicker({
    super.key,
    this.diveId,
    this.diveCenterId,
    required this.selectedBuddies,
    required this.onChanged,
    this.diverRoleIds = const [],
    this.onDiverRoleChanged,
    this.keepRoleIds = const {},
    this.diveOwnerId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final roles = ref.watch(allDiveRolesProvider).value ?? const <DiveRole>[];
    final hiddenRoleIds = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.diveRoles),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              context.l10n.buddies_title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            TextButton.icon(
              onPressed: () => _showBuddySelectionSheet(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: Text(context.l10n.buddies_picker_add),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Pinned Me chip + selected buddies as chips
        if (onDiverRoleChanged != null || selectedBuddies.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onDiverRoleChanged != null)
                _MeChip(
                  diverRoleIds: diverRoleIds,
                  onChanged: onDiverRoleChanged!,
                  keepRoleIds: keepRoleIds,
                  diveOwnerId: diveOwnerId,
                ),
              ...selectedBuddies.map((bwr) {
                return _BuddyChip(
                  buddyWithRole: bwr,
                  roles: roles,
                  hiddenRoleIds: hiddenRoleIds,
                  keepRoleIds: keepRoleIds,
                  onCreateCustomRole: (name) =>
                      _createCustomRole(context, ref, name),
                  onRemove: () {
                    final updated = selectedBuddies
                        .where((b) => b.buddy.id != bwr.buddy.id)
                        .toList();
                    onChanged(updated);
                  },
                  onRoleChanged: (picked) {
                    final updated = selectedBuddies.map((b) {
                      if (b.buddy.id == bwr.buddy.id) {
                        return BuddyWithRole(buddy: b.buddy, roles: picked);
                      }
                      return b;
                    }).toList();
                    onChanged(updated);
                  },
                );
              }),
            ],
          ),
        if (onDiverRoleChanged != null && selectedBuddies.isEmpty)
          const SizedBox(height: 8),
        if (selectedBuddies.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outline.withValues(alpha: 0.5),
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.people_outline,
                  size: 32,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                Text(
                  context.l10n.buddies_picker_noneSelected,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.l10n.buddies_picker_tapToAdd,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<DiveRole?> _createCustomRole(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    try {
      return await ref
          .read(diveRoleListNotifierProvider.notifier)
          .addDiveRoleByName(name);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveRoles_snackbar_errorAdding(e)),
          ),
        );
      }
      return null;
    }
  }

  void _showBuddySelectionSheet(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<List<BuddyWithRole>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _BuddySelectionSheet(
        selectedBuddies: selectedBuddies,
        diveCenterId: diveCenterId,
      ),
    );

    // Update parent with the final list when sheet closes
    if (result != null) {
      onChanged(result);
    }
  }
}

class _BuddyChip extends StatelessWidget {
  final BuddyWithRole buddyWithRole;
  final List<DiveRole> roles;

  /// Built-in roles hidden from the pickers (issue #401).
  final Set<String> hiddenRoleIds;

  /// Roles offered even when hidden.
  final Set<String> keepRoleIds;
  final VoidCallback onRemove;
  final ValueChanged<List<DiveRole>> onRoleChanged;
  final Future<DiveRole?> Function(String name) onCreateCustomRole;

  const _BuddyChip({
    required this.buddyWithRole,
    required this.roles,
    required this.onRemove,
    required this.onRoleChanged,
    required this.onCreateCustomRole,
    this.hiddenRoleIds = const {},
    this.keepRoleIds = const {},
  });

  @override
  Widget build(BuildContext context) {
    final roleLabel = buddyWithRole.roles.joinedLocalizedNames(context.l10n);
    return InputChip(
      tooltip: roleLabel,
      avatar: ProfileAvatar(
        photo: buddyWithRole.buddy.photo,
        initials: buddyWithRole.buddy.initials,
        backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
        textStyle: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [BuddyName.of(buddyWithRole.buddy), _RoleLine(roleLabel)],
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onDeleted: onRemove,
      onPressed: () => _showRoleSelector(context),
    );
  }

  void _showRoleSelector(BuildContext context) async {
    final selection = await showDiveRoleSelector(
      context,
      title: context.l10n.buddies_picker_selectRole(
        buddyWithRole.buddy.labelWithSuffix,
      ),
      roles: roles,
      selectedRoleIds: buddyWithRole.roleIds,
      hiddenRoleIds: hiddenRoleIds,
      keepRoleIds: keepRoleIds,
      onCreateCustomRole: onCreateCustomRole,
    );
    if (selection != null) {
      onRoleChanged(selection.isEmpty ? [DiveRole.builtInBuddy()] : selection);
    }
  }
}

/// A chip's role line: the joined role names on one line, ellipsized past a
/// chip-friendly width; the chip's tooltip carries the full text (#1221).
class _RoleLine extends StatelessWidget {
  final String label;

  const _RoleLine(this.label);

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 200),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Pinned chip for the active diver's own role on the dive (#547).
class _MeChip extends ConsumerWidget {
  final List<String> diverRoleIds;
  final ValueChanged<List<String>> onChanged;

  const _MeChip({
    required this.diverRoleIds,
    required this.onChanged,
    this.keepRoleIds = const {},
    this.diveOwnerId,
  });

  /// Roles offered even when hidden.
  final Set<String> keepRoleIds;

  /// See [BuddyPicker.diveOwnerId].
  final String? diveOwnerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final ownerAsync = ref.watch(diveOwnerProvider(diveOwnerId));
    final diver = ownerAsync.value;
    final pending = isDiveOwnerPending(ownerAsync);
    final rolesById =
        ref.watch(diveRoleMapProvider).value ?? const <String, DiveRole>{};
    final roleLabel = diverRoleIds.isEmpty
        ? context.l10n.buddies_picker_setMyRole
        : rolesForIds(
            diverRoleIds,
            rolesById,
          ).joinedLocalizedNames(context.l10n);
    return InputChip(
      tooltip: roleLabel,
      avatar: DiveOwnerAvatar(diver: diver, iconSize: 14, pending: pending),
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DiveOwnerName(diver: diver, pending: pending),
          _RoleLine(roleLabel),
        ],
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onPressed: () async {
        final roles =
            ref.read(allDiveRolesProvider).value ?? const <DiveRole>[];
        final selection = await showDiveRoleSelector(
          context,
          title: context.l10n.buddies_picker_selectMyRole,
          roles: roles,
          hiddenRoleIds: ref.read(
            hiddenBuiltInIdsProvider(BuiltInCatalog.diveRoles),
          ),
          keepRoleIds: keepRoleIds,
          allowEmpty: true,
          omitRoleIds: DiveRole.othersOnlyIds,
          selectedRoleIds: diverRoleIds,
        );
        if (selection != null) {
          onChanged([for (final r in selection) r.id]);
        }
      },
    );
  }
}

final _log = LoggerService.forClass(BuddyPicker);

class _BuddySelectionSheet extends ConsumerStatefulWidget {
  final List<BuddyWithRole> selectedBuddies;
  final String? diveCenterId;

  const _BuddySelectionSheet({
    required this.selectedBuddies,
    this.diveCenterId,
  });

  @override
  ConsumerState<_BuddySelectionSheet> createState() =>
      _BuddySelectionSheetState();
}

class _BuddySelectionSheetState extends ConsumerState<_BuddySelectionSheet> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _debouncedQuery = '';
  Timer? _debounceTimer;
  List<BuddyWithDiveCount>? _lastSearchResults;
  late List<BuddyWithRole> _localSelectedBuddies;

  /// The shop group sections folded in this sheet (issue #5814).
  Set<String> _foldedGroupIds = const {};

  /// The groups linked to the dive's centre (issue #5814). Listened to by
  /// hand, as the certifications are below: a `ref.watch` here would share
  /// `validatedCurrentDiverIdProvider` with the buddies the sheet watches,
  /// the diamond whose auto-pause assertion that comment describes.
  List<BuddyGroup> _linkedGroups = const [];
  Map<String, List<Certification>> _certsByBuddy =
      const <String, List<Certification>>{};

  @override
  void initState() {
    super.initState();
    _localSelectedBuddies = List.from(widget.selectedBuddies);
    // A manual listener rather than `ref.watch(allBuddyCertificationsProvider)`
    // in build(): this widget also watches allBuddiesProvider directly for
    // the buddy list, and allBuddyCertificationsProvider transitively
    // watches allBuddiesProvider too. Riverpod's TickerMode-driven
    // auto-pause (which pauses `ref.watch` subscriptions while this sheet
    // is covered by another route, e.g. pushing the new-buddy page) trips a
    // pausedActiveSubscriptionCount assertion on resume for that diamond
    // dependency. Manual listeners are exempt from auto-pause, sidestepping
    // the bug while staying reactive via setState.
    if (widget.diveCenterId case final centerId?) {
      ref.listenManual(buddyGroupsForCenterProvider(centerId), (_, next) {
        final value = next.value ?? const <BuddyGroup>[];
        if (mounted) setState(() => _linkedGroups = value);
      }, fireImmediately: true);
    }
    ref.listenManual(allBuddyCertificationsProvider, (previous, next) {
      final value = next.value ?? const <String, List<Certification>>{};
      if (mounted) setState(() => _certsByBuddy = value);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(certificationCatalogSyncProvider);
    final buddiesAsync = _debouncedQuery.isEmpty
        ? ref.watch(allBuddiesWithDiveCountProvider)
        : ref.watch(buddySearchWithDiveCountProvider(_debouncedQuery));
    final sort = ref.watch(buddyPickerSortProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.l10n.buddies_picker_selectBuddies,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, _localSelectedBuddies),
                    child: Text(context.l10n.buddies_picker_done),
                  ),
                ],
              ),
            ),

            // Search field
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: context.l10n.buddies_picker_searchHint,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: context.l10n.buddies_action_clearSearch,
                          onPressed: _clearSearch,
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: (value) {
                  setState(() => _searchQuery = value);
                  _debounceTimer?.cancel();
                  if (value.isEmpty) {
                    setState(() {
                      _debouncedQuery = '';
                      _lastSearchResults = null;
                    });
                  } else {
                    _debounceTimer = Timer(
                      const Duration(milliseconds: 300),
                      () {
                        if (mounted) {
                          setState(() => _debouncedQuery = value);
                        }
                      },
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 8),

            // Add new buddy button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                onPressed: _addNewBuddy,
                icon: const Icon(Icons.person_add),
                label: Text(context.l10n.buddies_picker_addNew),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 44),
                ),
              ),
            ),
            const SizedBox(height: 4),

            // Sort toggle (issue #638): alternates between dive-count-desc
            // (the default -- who do I dive with most) and alphabetical.
            // Favorites are pinned to the top regardless of this choice.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    final next = sort.field == BuddySortField.diveCount
                        // Text fields invert direction throughout this
                        // codebase: descending is what renders A->Z. Ascending
                        // here would flip the alphabetical toggle to Z->A.
                        ? const SortState(
                            field: BuddySortField.name,
                            direction: SortDirection.descending,
                          )
                        : const SortState(
                            field: BuddySortField.diveCount,
                            direction: SortDirection.descending,
                          );
                    ref
                        .read(settingsProvider.notifier)
                        .setBuddyPickerSort(next);
                  },
                  icon: Icon(sort.field.icon, size: 18),
                  label: Text(
                    '${context.l10n.buddies_action_sort}: '
                    '${sort.field.localizedName(context.l10n)}',
                  ),
                ),
              ),
            ),
            const Divider(height: 1),

            // Buddy list
            Expanded(
              child: buddiesAsync.when(
                data: (buddies) {
                  if (_debouncedQuery.isNotEmpty) {
                    _lastSearchResults = buddies;
                  }
                  if (buddies.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _searchQuery.isEmpty
                                ? Icons.people_outline
                                : Icons.search_off,
                            size: 48,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _searchQuery.isEmpty
                                ? context.l10n.buddies_picker_noBuddiesYet
                                : context.l10n.buddies_picker_noBuddiesFound,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    );
                  }

                  return _buildBuddyListView(
                    scrollController,
                    buddies,
                    _certsByBuddy,
                    sort,
                  );
                },
                loading: () {
                  if (_lastSearchResults != null &&
                      _lastSearchResults!.isNotEmpty) {
                    return Column(
                      children: [
                        const LinearProgressIndicator(),
                        Expanded(
                          child: _buildBuddyListView(
                            scrollController,
                            _lastSearchResults!,
                            _certsByBuddy,
                            sort,
                          ),
                        ),
                      ],
                    );
                  }
                  return const Center(child: CircularProgressIndicator());
                },
                error: (error, _) => Center(
                  child: Text('${context.l10n.common_label_error}: $error'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBuddyListView(
    ScrollController scrollController,
    List<BuddyWithDiveCount> buddies,
    Map<String, List<Certification>> certsByBuddy,
    SortState<BuddySortField> sort,
  ) {
    // Favorites are pinned to the top regardless of the chosen sort field
    // (issue #638); each partition is sorted independently so the toggle
    // still reorders within both groups.
    final (:favorites, :others) = pinFavoriteBuddiesToTop(buddies, sort);
    // The dive centre's people first (issue #5814).
    final linked = _linkedGroups;
    final rows = buddyPickerRows(
      buildBuddyPickerSections(
        ordered: [...favorites, ...others],
        linkedGroups: linked,
        foldedGroupIds: _foldedGroupIds,
        // The query the rows shown were filtered by, so the layout changes
        // when the results do.
        searching: _debouncedQuery.isNotEmpty,
      ),
      favoritesLabel: context.l10n.diveLog_filterChip_favorites,
      allLabel: context.l10n.buddies_picker_allBuddies,
    );

    return ListView.builder(
      controller: scrollController,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        if (row.isDivider) return const Divider(height: 1);
        if (row.group case final group?) {
          return BuddyPickerSectionHeader(
            group: group,
            count: row.groupCount,
            folded: row.groupFolded,
            onToggle: () => setState(() {
              _foldedGroupIds = _foldedGroupIds.contains(group.id)
                  ? {
                      for (final id in _foldedGroupIds)
                        if (id != group.id) id,
                    }
                  : {..._foldedGroupIds, group.id};
            }),
          );
        }
        if (row.header != null) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              row.header!,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          );
        }

        final buddy = row.entry!.buddy;
        final diveCount = row.entry!.diveCount;
        final isSelected = _localSelectedBuddies.any(
          (b) => b.buddy.id == buddy.id,
        );
        final selectedRoles = _localSelectedBuddies
            .where((b) => b.buddy.id == buddy.id)
            .map((b) => b.roles)
            .firstOrNull;
        final certLine = buddyCertificationLineL10n(
          buddy,
          context.l10n,
          catalog: context.certificationCatalog,
        );

        return ListTile(
          // Selection wins over the photo: a checked row must read as checked
          // at a glance, which a face would undercut.
          leading: isSelected
              ? CircleAvatar(
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.primaryContainer,
                  child: Icon(
                    Icons.check,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                )
              : ProfileAvatar(
                  photo: buddy.photo,
                  initials: buddy.initials,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  foregroundColor: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant,
                ),
          title: BuddyName.of(buddy, maxLines: null),
          isThreeLine: certLine != null && isSelected,
          // The role chip sits under the name rather than in trailing: a
          // ListTile measures trailing before the title, so a text-bearing
          // chip there squeezes the name to one fragment per line on a
          // phone or in a longer translation (issue #2717).
          subtitle: certLine == null && !isSelected
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (certLine != null) Text(certLine),
                    if (isSelected)
                      Chip(
                        label: Text(
                          selectedRoles?.joinedLocalizedNames(context.l10n) ??
                              context.l10n.diveRole_builtin_buddy,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (diveCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    context.l10n.buddies_label_diveCount(diveCount),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              BuddyFavoriteButton(
                buddyId: buddy.id,
                isFavorite: buddy.isFavorite,
                iconSize: 20,
                unselectedColor: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          onTap: () {
            if (isSelected) {
              _removeBuddy(buddy.id);
            } else {
              _showRoleSelectorForBuddy(
                context,
                buddy,
                certsByBuddy[buddy.id] ?? const [],
              );
            }
          },
        );
      },
    );
  }

  void _clearSearch() {
    _searchController.clear();
    _debounceTimer?.cancel();
    setState(() {
      _searchQuery = '';
      _debouncedQuery = '';
      _lastSearchResults = null;
    });
  }

  /// Opens a new buddy named from the search (issue #1987), read from the
  /// field so a name typed just before the tap is whole, then puts the
  /// buddy created on the dive through the role sheet, as tapping a row
  /// does. The search is cleared so the full list shows the buddy checked.
  Future<void> _addNewBuddy() async {
    final name = _searchController.text.trim();
    final created = await context.push<Buddy>(
      '/buddies/new',
      extra: name.isEmpty ? null : NewBuddySeed(name: name).toRouteExtra(),
    );
    if (created == null || !mounted) return;
    ref.invalidate(allBuddiesProvider);
    ref.invalidate(allBuddiesWithDiveCountProvider);
    _clearSearch();
    // The page can save certifications with the buddy; read them so the
    // role sheet floats their professional roles, as a row tap does.
    final certs = await _certificationsOf(created.id);
    if (!mounted) return;
    _showRoleSelectorForBuddy(context, created, certs);
  }

  /// [buddyId]'s certifications, read fresh (the list just changed), or
  /// none when they cannot be read: the role sheet then keeps its order.
  Future<List<Certification>> _certificationsOf(String buddyId) async {
    try {
      final all = await ref.read(allBuddyCertificationsProvider.future);
      return all[buddyId] ?? const [];
    } catch (error, stackTrace) {
      _log.warning(
        'No certifications for a new buddy\'s role sheet',
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  void _removeBuddy(String buddyId) {
    setState(() {
      _localSelectedBuddies = _localSelectedBuddies
          .where((b) => b.buddy.id != buddyId)
          .toList();
    });
  }

  void _addBuddy(Buddy buddy, List<DiveRole> roles) {
    final existing = _localSelectedBuddies.indexWhere(
      (b) => b.buddy.id == buddy.id,
    );
    setState(() {
      if (existing >= 0) {
        // Update roles
        _localSelectedBuddies = [
          ..._localSelectedBuddies.sublist(0, existing),
          BuddyWithRole(buddy: buddy, roles: roles),
          ..._localSelectedBuddies.sublist(existing + 1),
        ];
      } else {
        _localSelectedBuddies = [
          ..._localSelectedBuddies,
          BuddyWithRole(buddy: buddy, roles: roles),
        ];
      }
    });
  }

  void _showRoleSelectorForBuddy(
    BuildContext context,
    Buddy buddy,
    List<Certification> certs,
  ) async {
    final roles = ref.read(allDiveRolesProvider).value ?? const <DiveRole>[];
    final selection = await showDiveRoleSelector(
      context,
      title: context.l10n.buddies_picker_selectRole(buddy.labelWithSuffix),
      roles: roles,
      hiddenRoleIds: ref.read(
        hiddenBuiltInIdsProvider(BuiltInCatalog.diveRoles),
      ),
      credentialRoleIds: _professionalRoleIds(certs),
      onCreateCustomRole: _createCustomRole,
    );
    if (selection != null) {
      _addBuddy(
        buddy,
        selection.isEmpty ? [DiveRole.builtInBuddy()] : selection,
      );
    }
  }

  /// Dive-role ids this buddy plausibly acts as professionally, derived from
  /// their certification levels; floats those roles to the top of the sheet
  /// and badges them (replaces the buddy_roles credential lookup).
  Set<String> _professionalRoleIds(List<Certification> certs) {
    final ids = <String>{};
    for (final cert in certs) {
      final level = CertificationLevel.fromId(cert.level);
      if (level == null) continue;
      if (level.isInstructorLevel) ids.add(DiveRole.instructorId);
      if (level == CertificationLevel.diveMaster) {
        ids.add(DiveRole.diveMasterId);
      }
      if (level == CertificationLevel.diveGuide) {
        ids.add(DiveRole.diveGuideId);
      }
    }
    return ids;
  }

  Future<DiveRole?> _createCustomRole(String name) async {
    try {
      return await ref
          .read(diveRoleListNotifierProvider.notifier)
          .addDiveRoleByName(name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveRoles_snackbar_errorAdding(e)),
          ),
        );
      }
      return null;
    }
  }
}
