import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

/// Whose dives a pushed dive list shows, or null for the active diver's.
///
/// Only the pushed logbook changes scope. Creating a dive and all other
/// profile operations still use the active diver.
final pushedDiveOwnerProvider = StateProvider<String?>((ref) => null);

/// The diver whose dives the list shows.
final diveListDiverIdProvider = Provider<String?>(
  (ref) =>
      ref.watch(pushedDiveOwnerProvider) ?? ref.watch(currentDiverIdProvider),
);

/// The diver whose dives the list shows when that is NOT the active diver,
/// else null: a list pushed from the active diver's own course has an owner
/// too, but nothing on it needs to change.
///
/// What a list offers beside its rows (names, choices, exports) reads this to
/// serve that diver, and what can only act for the active diver stands aside.
final otherDiveListOwnerProvider = Provider<String?>((ref) {
  final owner = ref.watch(pushedDiveOwnerProvider);
  if (owner == null) return null;
  // With no profile chosen yet, the app falls back to the default diver.
  final active =
      ref.watch(currentDiverIdProvider) ??
      ref.watch(validatedCurrentDiverIdProvider).value;
  return owner == active ? null : owner;
});
