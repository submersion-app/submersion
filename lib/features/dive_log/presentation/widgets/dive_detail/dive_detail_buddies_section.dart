import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/ordering/id_order.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/buddies_by_role_order.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/legacy_buddy_text_section.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_buddies_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/logged_with_tiles.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_list_display.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/widgets/dive_owner_avatar.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// The Buddies card.
class DiveBuddiesSection extends ConsumerWidget {
  const DiveBuddiesSection({super.key, required this.dive});

  final Dive dive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stored = ref.watch(buddiesForDiveProvider(dive.id));
    // During a sitting that changed them, the sitting's buddies (issue
    // #4527); otherwise the stored ones.
    final edit = RecordEditScope.maybeOf<Dive>(context);
    final session = edit?.session;
    final held = session != null && diveBuddiesList.isChanged(session)
        ? diveBuddiesList.current(session)
        : null;
    final buddiesAsync = held == null ? stored : AsyncValue.data(held);
    // People and their roles in the diver's own role order (issue #5581).
    final ranks = ref.watch(diveRoleRanksProvider);
    // Only the own-role row needs the dive's owner; it draws a placeholder
    // while the owner loads rather than holding back the whole card.
    final ownerAsync = dive.diverRoleIds.isEmpty
        ? null
        : ref.watch(diveOwnerProvider(dive.diverId));

    return buddiesAsync.when(
      data: (buddies) {
        // The dive_buddies junction is authoritative once it holds anyone.
        // The legacy free-text dives.buddy and dives.dive_master columns are
        // only a fallback for a dive whose people were never linked, such as
        // a CSV import, so such a dive is not called solo, and the section
        // offers to link the text to buddy records (#1831). A text holding
        // only a placeholder like "None" does not count.
        final showLegacyText =
            buddies.isEmpty && LegacyBuddyTextSection.hasContent(dive);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Its pencil, while the dive is unlocked.
                RecordCardHeader(
                  title: context.l10n.diveLog_detail_section_buddies,
                  trailing: buddies.isEmpty
                      ? null
                      : Text(
                          context.l10n.diveLog_detail_buddyCount(
                            buddies.length,
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                ),
                const Divider(),
                if (ownerAsync != null)
                  _buildMyRoleTile(context, ref, ownerAsync),
                if (showLegacyText)
                  // On a page that offers editing, linking is done in the
                  // open card, where the sitting holds it.
                  LegacyBuddyTextSection(dive: dive, linkShown: edit == null)
                else if (buddies.isEmpty && dive.diverRoleIds.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.l10n.diveLog_detail_soloDive,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  )
                else
                  for (final bwr in buddiesInRoleOrder(buddies, ranks))
                    _buildBuddyTile(context, bwr, ranks),
                // Other profiles' logs of this outing (issue #2002).
                LoggedWithTiles(diveId: dive.id),
              ],
            ),
          ),
        );
      },
      loading: () => const Card(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget _buildBuddyTile(
    BuildContext context,
    BuddyWithRole bwr,
    Map<String, int> ranks,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ProfileAvatar(
        photo: bwr.buddy.photo,
        initials: bwr.buddy.initials,
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      title: BuddyName.of(bwr.buddy, maxLines: null),
      subtitle: Text(
        rolesInDiverOrder(bwr.roles, ranks).joinedLocalizedNames(context.l10n),
      ),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: () => context.push('/buddies/${bwr.buddy.id}'),
    );
  }

  /// The diver's own roles on this dive (#547, #1221), shown above buddies,
  /// with the dive owner's photo and name like the edit view's Me chip
  /// (#4458).
  Widget _buildMyRoleTile(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<Diver?> ownerAsync,
  ) {
    final rolesById =
        ref.watch(diveRoleMapProvider).value ?? const <String, DiveRole>{};
    final label = rolesForIds(
      sortedByIdRank(dive.diverRoleIds, ref.watch(diveRoleRanksProvider)),
      rolesById,
    ).joinedLocalizedNames(context.l10n);
    final owner = ownerAsync.value;
    final pending = isDiveOwnerPending(ownerAsync);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: DiveOwnerAvatar(diver: owner, pending: pending),
      title: DiveOwnerName(diver: owner, pending: pending),
      subtitle: Text(label),
    );
  }
}
