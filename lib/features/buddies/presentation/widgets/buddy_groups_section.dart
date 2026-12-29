import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_groups_sitting.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_name_dialog.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_menu_item.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_load_failed.dart';

/// A buddy's groups (issue #5814): chips that open each group. In the
/// page's sitting ([editing]) the chips can be removed and the buddy added
/// to another group, or to a new one made on the spot; the choice is held
/// until Save. [shown] is the sitting a closed card shows.
///
/// Only the active profile's groups are shown: the sitting holds every
/// group the buddy is in, and writes back only what it changed.
class BuddyGroupsSection extends ConsumerWidget {
  const BuddyGroupsSection({
    super.key,
    required this.buddyId,
    this.editing,
    this.shown,
  });

  final String buddyId;
  final EditSession<Buddy>? editing;
  final EditSession<Buddy>? shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sitting = editing ?? shown;
    if (sitting == null) return _build(context, ref, null);
    return ListenableBuilder(
      listenable: sitting,
      builder: (context, _) => _build(context, ref, sitting),
    );
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    EditSession<Buddy>? sitting,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final stored =
        ref.watch(buddyGroupsForBuddyProvider(buddyId)).value ??
        const <BuddyGroup>[];
    final mineValue = ref.watch(buddyGroupsProvider).value;
    final mine = mineValue ?? const <BuddyGroup>[];
    final mineById = {for (final g in mine) g.id: g};
    final held = sitting == null ? null : buddyGroupsList.current(sitting);
    // Until the profile's groups load, the stored list (already the
    // profile's own) stands in, so the card never flashes empty.
    final shownGroups = held == null || mineValue == null
        ? stored
        : [
            // The sitting holds ids only; the profile's own list names them.
            for (final g in held) ?mineById[g.id],
          ];
    final title = l10n.buddies_section_groups;

    if (editing case final session?) {
      if (buddyGroupsList.failed(session)) {
        return SittingLoadFailed(onRetry: () => buddyGroupsList.load(session));
      }
      if (held == null || mineValue == null) {
        return const Padding(
          padding: EdgeInsets.all(Spacing.s16),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      final heldIds = {for (final g in held) g.id};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: Spacing.s8),
          Wrap(
            spacing: Spacing.s8,
            runSpacing: Spacing.s8,
            children: [
              for (final g in shownGroups)
                InputChip(
                  avatar: Icon(_iconOf(g)),
                  label: Text(g.name, overflow: TextOverflow.ellipsis),
                  deleteIcon: const Icon(Icons.close),
                  deleteButtonTooltipMessage: l10n.buddies_groups_removeFrom(
                    g.name,
                  ),
                  onDeleted: () => buddyGroupsList.set(session, [
                    for (final h in held)
                      if (h.id != g.id) h,
                  ]),
                ),
            ],
          ),
          const SizedBox(height: Spacing.s8),
          MenuAnchor(
            menuChildren: [
              for (final g in mine)
                if (!heldIds.contains(g.id))
                  MenuItemButton(
                    leadingIcon: Icon(_iconOf(g)),
                    onPressed: () => buddyGroupsList.set(session, [...held, g]),
                    child: Text(g.name),
                  ),
              MenuItemButton(
                leadingIcon: const Icon(Icons.add),
                onPressed: () => _createGroup(context, ref, session, held),
                child: Text(l10n.buddies_groups_newEllipsis),
              ),
            ],
            builder: (context, controller, _) => TextButton.icon(
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              icon: const Icon(Icons.group_add_outlined),
              label: Text(l10n.buddies_groups_addToGroup),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            if (sitting != null) RecordCardPencil(cardTitle: title),
          ],
        ),
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            for (final g in shownGroups)
              if (offersLogbookChanges)
                ActionChip(
                  avatar: Icon(_iconOf(g)),
                  label: Text(g.name, overflow: TextOverflow.ellipsis),
                  onPressed: () => context.push('$buddyGroupsLocation/${g.id}'),
                )
              else
                // A group's page only edits it.
                Chip(
                  avatar: Icon(_iconOf(g)),
                  label: Text(g.name, overflow: TextOverflow.ellipsis),
                ),
          ],
        ),
      ],
    );
  }

  static IconData _iconOf(BuddyGroup g) =>
      g.isShop ? Icons.storefront_outlined : Icons.groups_outlined;

  /// Asks for a name, makes the group at once (as a tag made while picking
  /// is), and holds the buddy in it.
  Future<void> _createGroup(
    BuildContext context,
    WidgetRef ref,
    EditSession<Buddy> session,
    List<BuddyGroup> held,
  ) async {
    final name = await showBuddyGroupNameDialog(
      context,
      existingNames: [
        for (final g in ref.read(buddyGroupsProvider).value ?? const []) g.name,
      ],
    );
    if (name == null || !context.mounted) return;
    final created = await createBuddyGroupOrTell(context, ref, name);
    if (created == null || !context.mounted) return;
    // What the sitting holds now: it may have changed while the dialog was up.
    buddyGroupsList.set(session, [
      ...buddyGroupsList.current(session) ?? held,
      created,
    ]);
  }
}

final _log = LoggerService.forClass(BuddyGroupsSection);

/// Makes a group named [name] for the active profile (issue #5814): the
/// group, or null after telling the diver the write failed.
Future<BuddyGroup?> createBuddyGroupOrTell(
  BuildContext context,
  WidgetRef ref,
  String name,
) async {
  final failed = context.l10n.buddies_groups_saveFailed;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    if (diverId == null) throw StateError('No active diver');
    final now = DateTime.now().toUtc();
    return await ref
        .read(buddyGroupRepositoryProvider)
        .createGroup(
          BuddyGroup(
            id: '',
            diverId: diverId,
            name: name,
            createdAt: now,
            updatedAt: now,
          ),
        );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to create buddy group',
      error: e,
      stackTrace: stackTrace,
    );
    messenger?.showSnackBar(SnackBar(content: Text(failed)));
    return null;
  }
}
