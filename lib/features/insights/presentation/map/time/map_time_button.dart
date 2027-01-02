import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens and closes the Insights map's time slider. While the slider is
/// closed over a narrowed map it carries a dot, and its tooltip says why:
/// a map that shows part of the log must never look like all of it.
class MapTimeButton extends ConsumerWidget {
  const MapTimeButton({super.key, required this.open, required this.onPressed});

  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final hidden =
        !open &&
        ref.watch(mapShownTimeRangeProvider.select((range) => range != null));
    return IconButton(
      key: const ValueKey('insights_map_time_button'),
      iconSize: 22,
      isSelected: open,
      tooltip: open
          ? l10n.insights_map_time_hide
          : hidden
          ? '${l10n.insights_map_time_show}\n${l10n.insights_map_time_narrowed}'
          : l10n.insights_map_time_show,
      icon: Badge(isLabelVisible: hidden, child: const Icon(Icons.schedule)),
      selectedIcon: const Badge(
        isLabelVisible: false,
        child: Icon(Icons.schedule),
      ),
      onPressed: onPressed,
    );
  }
}
