import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/widgets/immich_scan_icon.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One item of a photos card's add menu.
class MediaAddEntry {
  const MediaAddEntry({
    required this.label,
    required this.icon,
    required this.onSelected,
  });

  final String label;
  final Widget icon;
  final VoidCallback onSelected;
}

/// The scans of the photo services that can scan here: Lightroom (while its
/// UI is enabled) and Immich (while an account has its key on this device).
/// A null callback leaves its service out.
List<MediaAddEntry> photoServiceScanEntries(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onLightroom,
  VoidCallback? onImmich,
}) {
  final l10n = context.l10n;
  final immichReady =
      onImmich != null &&
      (ref.watch(immichSignedInIdsProvider).value?.isNotEmpty ?? false);
  return [
    if (lightroomUiEnabled && onLightroom != null)
      MediaAddEntry(
        label: l10n.settings_lightroom_scanNow,
        icon: const Icon(Icons.cloud_sync_outlined),
        onSelected: onLightroom,
      ),
    if (immichReady)
      MediaAddEntry(
        label: l10n.media_immich_scanTooltip,
        icon: const ImmichScanIcon(),
        onSelected: onImmich,
      ),
  ];
}

/// A photos card's one add control: what adds files ([adds]), then, below
/// a divider, what scans for photos ([scans]). One entry in all is a plain
/// button drawn with that entry's own icon, so a scan never shows as an
/// add; none is nothing.
///
/// The scans live here rather than as icons of their own so the header of
/// a dive or trip card stays at a few controls on a phone, however many
/// photo services are signed in.
class MediaAddMenu extends StatelessWidget {
  const MediaAddMenu({
    super.key,
    required this.tooltip,
    this.adds = const [],
    this.scans = const [],
  });

  final String tooltip;
  final List<MediaAddEntry> adds;
  final List<MediaAddEntry> scans;

  @override
  Widget build(BuildContext context) {
    final entries = [...adds, ...scans];
    if (entries.isEmpty) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.primary;
    if (entries.length == 1) {
      final only = entries.single;
      return IconButton(
        icon: IconTheme.merge(
          data: IconThemeData(color: color),
          child: only.icon,
        ),
        visualDensity: VisualDensity.compact,
        tooltip: only.label,
        onPressed: only.onSelected,
      );
    }
    return PopupMenuButton<int>(
      icon: Icon(Icons.add_photo_alternate, color: color),
      tooltip: tooltip,
      onSelected: (index) => entries[index].onSelected(),
      itemBuilder: (context) => [
        for (var i = 0; i < adds.length; i++) _item(i, adds[i]),
        if (adds.isNotEmpty && scans.isNotEmpty) const PopupMenuDivider(),
        for (var i = 0; i < scans.length; i++) _item(adds.length + i, scans[i]),
      ],
    );
  }

  static PopupMenuItem<int> _item(
    int index,
    MediaAddEntry entry,
  ) => PopupMenuItem<int>(
    value: index,
    child: Row(
      children: [
        IconTheme.merge(data: const IconThemeData(size: 20), child: entry.icon),
        const SizedBox(width: Spacing.s12),
        // Wraps rather than overflows: some translations are long.
        Flexible(child: Text(entry.label)),
      ],
    ),
  );
}
