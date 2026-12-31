import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';

/// The key of a selection that stands for several marks. No mark has it,
/// so no single mark reads as selected while a group's card is open.
const String kMapGroupSelectionKey = '#group';

/// What tells one set of mark keys from another without sorting them: a
/// merged mark is rebuilt as the map moves, and it can hold every dive of
/// a long log.
int mapGroupFingerprint(Iterable<String> keys) {
  var mix = 0;
  for (final key in keys) {
    mix ^= key.hashCode;
  }
  return mix;
}

/// What has its card open on the Insights map: a layer and that layer's
/// own key for the mark (issue #6086), or the marks a merged mark stands
/// for ([InsightsMapSelection.group]). One for the whole map, so tapping a
/// photo closes a site's card.
@immutable
class InsightsMapSelection {
  const InsightsMapSelection(this.layerId, this.key)
    : members = const [],
      _fingerprint = 0;

  /// The marks with the keys [members], selected as one: what a merged
  /// mark opens when it holds too many to spread in place. Two groups of
  /// the same marks are equal in whatever order the map hands them over.
  InsightsMapSelection.group(this.layerId, Iterable<String> members)
    : key = kMapGroupSelectionKey,
      members = List.unmodifiable(members),
      _fingerprint = mapGroupFingerprint(members);

  final String layerId;
  final String key;

  /// The keys of a group's marks; empty for a single mark.
  final List<String> members;
  final int _fingerprint;

  bool get isGroup => key == kMapGroupSelectionKey;

  /// Whether this is the group of [layerId]'s [count] marks whose keys
  /// have this [fingerprint] (see [mapGroupFingerprint]).
  bool isGroupOf(String layerId, int count, int fingerprint) =>
      isGroup &&
      this.layerId == layerId &&
      members.length == count &&
      _fingerprint == fingerprint;

  @override
  bool operator ==(Object other) =>
      other is InsightsMapSelection &&
      other.layerId == layerId &&
      other.key == key &&
      other.members.length == members.length &&
      other._fingerprint == _fingerprint;

  @override
  int get hashCode => Object.hash(layerId, key, members.length, _fingerprint);

  @override
  String toString() => isGroup
      ? 'InsightsMapSelection($layerId, ${members.length} marks)'
      : 'InsightsMapSelection($layerId, $key)';
}

/// The selected mark, if any. Session only.
final selectedMapItemProvider = StateProvider<InsightsMapSelection?>(
  (ref) => null,
);

/// What a tap on the mark [key] of [layerId] leaves selected: that mark,
/// or nothing when it was the selected one.
InsightsMapSelection? toggledMapSelection(
  InsightsMapSelection? current,
  String layerId,
  String key,
) {
  final tapped = InsightsMapSelection(layerId, key);
  return current == tapped ? null : tapped;
}

/// Selects the mark, or clears it when it is already selected.
void toggleMapSelection(WidgetRef ref, String layerId, String key) {
  final selection = ref.read(selectedMapItemProvider.notifier);
  selection.state = toggledMapSelection(selection.state, layerId, key);
}

/// Whether exactly this mark is selected. A mark watches this, so a tap
/// rebuilds the two marks it touches and not the marker list.
ProviderListenable<bool> isMapItemSelected(String layerId, String key) =>
    selectedMapItemProvider.select(
      (s) => s != null && s.layerId == layerId && s.key == key,
    );

/// Selects the marks [keys] as one group, or clears it when that group is
/// already selected.
void toggleMapGroupSelection(WidgetRef ref, String layerId, List<String> keys) {
  final selection = ref.read(selectedMapItemProvider.notifier);
  final tapped = InsightsMapSelection.group(layerId, keys);
  selection.state = selection.state == tapped ? null : tapped;
}

/// Whether the group of exactly these marks is selected.
ProviderListenable<bool> isMapGroupSelected(String layerId, List<String> keys) {
  final count = keys.length;
  final fingerprint = mapGroupFingerprint(keys);
  return selectedMapItemProvider.select(
    (s) => s != null && s.isGroupOf(layerId, count, fingerprint),
  );
}

/// A merged mark that is told whether its group's card is open, so it can
/// draw the ring a selected mark carries. It watches only that, so opening
/// a card rebuilds the marks it touches and nothing else.
class MapGroupSelected extends ConsumerWidget {
  const MapGroupSelected({
    super.key,
    required this.layerId,
    required this.keys,
    required this.builder,
  });

  final String layerId;
  final List<String> keys;
  final Widget Function(BuildContext context, bool selected) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      builder(context, ref.watch(isMapGroupSelected(layerId, keys)));
}

/// What a layer's card returns when its key is no longer in the loaded
/// data (the filter changed, the record was deleted): it clears the
/// selection after this frame and draws nothing, so the legend comes back.
class ClearMapSelection extends ConsumerStatefulWidget {
  const ClearMapSelection({super.key});

  @override
  ConsumerState<ClearMapSelection> createState() => _ClearMapSelectionState();
}

class _ClearMapSelectionState extends ConsumerState<ClearMapSelection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(selectedMapItemProvider.notifier).state = null;
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
