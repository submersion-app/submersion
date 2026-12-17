import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_multi_select_sheet.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_picker.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';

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
  bool _loading = true;
  bool _nameMissing = false;

  /// Opened for a group that no longer exists (deleted here, or by a sync):
  /// nothing to edit, and Save must not make a new one in its place.
  bool _gone = false;

  bool get _isNew => widget.groupId == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.groupId;
    final group = id == null
        ? null
        : await ref.read(buddyGroupRepositoryProvider).getGroup(id);
    if (!mounted) return;
    setState(() {
      _original = group;
      _name.text = group?.name ?? '';
      _notes.text = group?.notes ?? '';
      _centerId = group?.diveCenterId;
      _members = {...?group?.memberIds};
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
    final repository = ref.read(buddyGroupRepositoryProvider);
    if (_gone) return;
    final original = _original;
    if (original == null) {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId == null) return;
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
      await repository.setMembers(original.id, _members);
    }
    if (mounted) await Navigator.of(context).maybePop();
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
    if (confirmed != true) return;
    await ref.read(buddyGroupRepositoryProvider).deleteGroup(original.id);
    if (mounted) await Navigator.of(context).maybePop();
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isNew ? l10n.buddies_groups_new : l10n.buddies_groups_edit,
        ),
        actions: [
          if (!_isNew && !_gone)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l10n.buddies_groups_delete,
              onPressed: _loading ? null : _delete,
            ),
          if (!_gone)
            AppBarTextAction(
              label: l10n.common_action_save,
              onPressed: _loading ? null : _save,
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
    );
  }
}
