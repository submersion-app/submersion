import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_multi_select_sheet.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_picker.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';

/// The longest group name, the same limit agent writes keep.
const int buddyGroupNameMaxLength = 100;

/// Creates a buddy group, or edits the one with [groupId] (issue #5814):
/// its name, the dive centre that makes it a shop's people, notes, and its
/// members.
class BuddyGroupEditPage extends ConsumerStatefulWidget {
  const BuddyGroupEditPage({super.key, this.groupId});

  final String? groupId;

  @override
  ConsumerState<BuddyGroupEditPage> createState() => _BuddyGroupEditPageState();
}

class _BuddyGroupEditPageState extends ConsumerState<BuddyGroupEditPage> {
  final _name = TextEditingController();
  final _notes = TextEditingController();
  BuddyGroup? _original;
  String? _centerId;
  Set<String> _members = {};

  /// The members as loaded: Save applies only what the page added or
  /// removed, so a member a sync or the buddy page added meanwhile stays.
  Set<String> _loadedMembers = {};
  bool _loading = true;
  bool _nameMissing = false;

  /// Opened for a group that no longer exists (deleted here, or by a sync):
  /// nothing to edit, and Save must not make a new one in its place.
  bool _gone = false;

  /// A save or delete is running: a second tap would repeat it.
  bool _saving = false;

  static final _log = LoggerService.forClass(BuddyGroupEditPage);

  /// Shows [message] for a read or write that failed.
  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _isNew => widget.groupId == null;

  /// Whether the page holds edits not yet saved.
  bool get _dirty {
    if (_loading || _gone) return false;
    final original = _original;
    final members =
        _members.length != _loadedMembers.length ||
        !_members.containsAll(_loadedMembers);
    if (original == null) {
      return _name.text.trim().isNotEmpty ||
          _notes.text.trim().isNotEmpty ||
          _centerId != null ||
          members;
    }
    return _name.text.trim() != original.name ||
        _notes.text.trim() != original.notes ||
        _centerId != original.diveCenterId ||
        members;
  }

  /// Asks whether to drop the page's unsaved edits.
  Future<bool> _confirmDiscard() async {
    final l10n = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.forms_discard_title),
        content: Text(l10n.forms_discard_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.forms_discard_keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.forms_discard_discard),
          ),
        ],
      ),
    );
    return discard == true;
  }

  /// Leaves the page after a save or delete, past the unsaved-edits guard.
  void _close() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.groupId;
    BuddyGroup? group;
    try {
      // Only the active profile's own group opens: another profile's id
      // reads as gone (issue #5814).
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      group = id == null || diverId == null
          ? null
          : await ref
                .read(buddyGroupRepositoryProvider)
                .getGroup(id, diverId: diverId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load buddy group $id',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      // Nothing to edit: shown as gone, with no Save to make a new one.
      setState(() {
        _gone = true;
        _loading = false;
      });
      _tell(context.l10n.buddies_groups_loadFailed);
      return;
    }
    if (!mounted) return;
    setState(() {
      _original = group;
      _name.text = group?.name ?? '';
      _notes.text = group?.notes ?? '';
      _centerId = group?.diveCenterId;
      _members = {...?group?.memberIds};
      _loadedMembers = {..._members};
      _gone = id != null && group == null;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool _isDuplicateName(List<BuddyGroup> groups) {
    final key = textSortKey(_name.text.trim());
    return key.isNotEmpty &&
        groups.any(
          (g) => g.id != widget.groupId && textSortKey(g.name.trim()) == key,
        );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameMissing = true);
      return;
    }
    if (_gone || _saving) return;
    setState(() => _saving = true);
    final repository = ref.read(buddyGroupRepositoryProvider);
    final failed = context.l10n.buddies_groups_saveFailed;
    try {
      await _write(repository, name);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save buddy group',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _saving = false);
      _tell(failed);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _close();
  }

  Future<void> _write(BuddyGroupRepository repository, String name) async {
    final original = _original;
    if (original == null) {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      // No profile to own it: a failure, not a silent no-op the page would
      // close on as if it saved.
      if (diverId == null) throw StateError('No active diver');
      final now = DateTime.now().toUtc();
      await repository.createGroup(
        BuddyGroup(
          id: '',
          diverId: diverId,
          name: name,
          diveCenterId: _centerId,
          notes: _notes.text,
          memberIds: _members.toList(),
          createdAt: now,
          updatedAt: now,
        ),
      );
    } else {
      await repository.updateGroup(
        original.copyWith(
          name: name,
          diveCenterId: _centerId,
          notes: _notes.text,
        ),
      );
      // Only what the page changed (issue #5814): a member added elsewhere
      // since the page loaded is kept.
      for (final id in _members.difference(_loadedMembers)) {
        await repository.addBuddyToGroup(original.id, id);
      }
      for (final id in _loadedMembers.difference(_members)) {
        await repository.removeBuddyFromGroup(original.id, id);
      }
    }
  }

  Future<void> _delete() async {
    final original = _original;
    if (original == null) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.buddies_groups_delete),
        content: Text(l10n.buddies_groups_deleteConfirm(original.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.common_action_delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final failed = context.l10n.buddies_groups_deleteFailed;
    setState(() => _saving = true);
    try {
      await ref.read(buddyGroupRepositoryProvider).deleteGroup(original.id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete buddy group',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _saving = false);
      _tell(failed);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _close();
  }

  Future<void> _pickCenter() async {
    final centers = ref.read(allDiveCentersProvider).value ?? const [];
    final selected = centers.where((c) => c.id == _centerId).firstOrNull;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scroll) => DiveCenterPickerSheet(
          scrollController: scroll,
          selectedCenter: selected,
          onCenterSelected: (center) =>
              Navigator.of(sheetContext).pop(center.id),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _centerId = picked);
  }

  Future<void> _addMembers() async {
    final chosen = await showBuddyMultiSelectSheet(context, initial: _members);
    if (chosen != null && mounted) setState(() => _members = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final groups = ref.watch(buddyGroupsProvider).value ?? const [];
    final buddies = {
      for (final b in ref.watch(allBuddiesProvider).value ?? const []) b.id: b,
    };
    final centers = ref.watch(allDiveCentersProvider).value ?? const [];
    final centerName = centers
        .where((c) => c.id == _centerId)
        .map((c) => c.name)
        .firstOrNull;
    final memberNames = [
      for (final id in _members)
        if (buddies[id] != null) (id: id, name: buddies[id]!.name),
    ]..sort((a, b) => compareTextForSort(a.name, b.name));

    return PopScope(
      // Not while a save runs; once saved or deleted, the page closes past
      // this guard with Navigator.pop.
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _saving) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard() && mounted) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isNew ? l10n.buddies_groups_new : l10n.buddies_groups_edit,
          ),
          actions: [
            if (!_isNew && !_gone)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: l10n.buddies_groups_delete,
                onPressed: _loading || _saving ? null : _delete,
              ),
            if (!_gone)
              AppBarTextAction(
                label: l10n.common_action_save,
                busy: _saving,
                onPressed: _loading || _saving ? null : _save,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _gone
            ? Center(child: Text(l10n.buddies_groups_notFound))
            : ListView(
                padding: const EdgeInsets.all(Spacing.s16),
                children: [
                  TextField(
                    key: const ValueKey('buddy-group-name'),
                    controller: _name,
                    maxLength: buddyGroupNameMaxLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.buddies_groups_name,
                      errorText: _nameMissing
                          ? l10n.buddies_groups_nameRequired
                          : null,
                      helperText: _isDuplicateName(groups)
                          ? l10n.buddies_groups_duplicateName
                          : null,
                    ),
                    onChanged: (_) => setState(() => _nameMissing = false),
                  ),
                  const SizedBox(height: Spacing.s8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.storefront_outlined),
                    title: Text(
                      centerName ?? l10n.buddies_groups_noCenter,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(l10n.buddies_groups_centerHelp),
                    trailing: _centerId == null
                        ? const Icon(Icons.chevron_right)
                        : IconButton(
                            key: const ValueKey('buddy-group-clear-center'),
                            icon: const Icon(Icons.close),
                            tooltip: l10n.buddies_groups_clearCenter,
                            onPressed: () => setState(() => _centerId = null),
                          ),
                    onTap: _pickCenter,
                  ),
                  const SizedBox(height: Spacing.s8),
                  TextField(
                    controller: _notes,
                    // Rebuilds so the unsaved-edits guard sees the change.
                    onChanged: (_) => setState(() {}),
                    minLines: 2,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.buddies_groups_notes,
                    ),
                  ),
                  const SizedBox(height: Spacing.s24),
                  Text(
                    '${l10n.buddies_groups_members} (${memberNames.length})',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: Spacing.s8),
                  Wrap(
                    spacing: Spacing.s8,
                    runSpacing: Spacing.s8,
                    children: [
                      for (final m in memberNames)
                        InputChip(
                          label: Text(m.name, overflow: TextOverflow.ellipsis),
                          deleteIcon: const Icon(Icons.close),
                          deleteButtonTooltipMessage: l10n
                              .buddies_groups_removeMember(m.name),
                          onDeleted: () => setState(
                            () => _members = {..._members}..remove(m.id),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Spacing.s8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _addMembers,
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: Text(l10n.buddies_groups_addMembers),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
