import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// How the diver has grouped the Buddies list (issue #5814): the active
/// diver's saved grouping, or none when there is none. Change it through
/// `ListArrangementWrites.setBuddyGroupBy`.
final buddyGroupByProvider = Provider<BuddyGroupBy>(
  (ref) =>
      decodeEnumName(
        ref.watch(
          settingsProvider.select((s) => s.listArrangements.buddyGroupBy),
        ),
        BuddyGroupBy.values,
      ) ??
      BuddyGroupBy.none,
);

/// The Buddies list's folded section keys (group or tag ids). Session-only,
/// as the Sites list's folds are.
final buddyFoldedGroupsProvider = StateProvider<Set<String>>(
  (ref) => const <String>{},
);
