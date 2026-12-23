import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';

/// The mark whose card is open on the Insights map: a layer and that
/// layer's own key for the mark (issue #6086). One for the whole map, so
/// tapping a photo closes a site's card.
@immutable
class InsightsMapSelection {
  const InsightsMapSelection(this.layerId, this.key);

  final String layerId;
  final String key;

  @override
  bool operator ==(Object other) =>
      other is InsightsMapSelection &&
      other.layerId == layerId &&
      other.key == key;

  @override
  int get hashCode => Object.hash(layerId, key);

  @override
  String toString() => 'InsightsMapSelection($layerId, $key)';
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
