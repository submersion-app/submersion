import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where a settings `ListTile`'s title starts: its 16 px padding, 40 px
/// leading slot and 16 px gap. Off the spacing scale on purpose, so the
/// switches line up under the Map Style row's title.
const double _settingsTitleInset = 72;

/// The three chart overlay switches, shared by the map layers menu and
/// Settings > Appearance so both show the same labels, hints and state
/// (issue #5356).
///
/// Depth contours is the existing synced `seascapeAppearance.mapDepthOverlay`
/// flag; seamarks and NOAA charts are their own diver settings.
class ChartOverlaySwitches extends ConsumerWidget {
  const ChartOverlaySwitches({
    super.key,
    this.dense = false,
    this.indentUnderLeading = false,
  });

  /// Compact rows for the map menu.
  final bool dense;

  /// Starts each row where a settings row's title starts (past its leading
  /// icon), so the switches read as part of the row above them.
  final bool indentUnderLeading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final notifier = ref.read(settingsProvider.notifier);
    final seamarks = ref.watch(settingsProvider.select((s) => s.mapSeamarks));
    final noaa = ref.watch(settingsProvider.select((s) => s.mapNoaaCharts));
    final appearance = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance),
    );

    Widget row({
      required String key,
      required bool value,
      required String title,
      required String hint,
      required ValueChanged<bool> onChanged,
    }) => SwitchListTile(
      key: ValueKey('map_overlay_$key'),
      dense: dense,
      contentPadding: indentUnderLeading
          ? const EdgeInsetsDirectional.only(
              start: _settingsTitleInset,
              end: Spacing.s24,
            )
          : null,
      value: value,
      title: Text(title),
      subtitle: Text(hint),
      onChanged: onChanged,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(
          key: 'seamarks',
          value: seamarks,
          title: l10n.maps_overlay_seamarks,
          hint: l10n.maps_overlay_seamarks_hint,
          onChanged: notifier.setMapSeamarks,
        ),
        row(
          key: 'noaa',
          value: noaa,
          title: l10n.maps_overlay_noaa,
          hint: l10n.maps_overlay_noaa_hint,
          onChanged: notifier.setMapNoaaCharts,
        ),
        row(
          key: 'depth',
          value: appearance.mapDepthOverlay,
          title: l10n.maps_overlay_depth,
          hint: l10n.maps_overlay_depth_hint,
          onChanged: (on) => notifier.setSeascapeAppearance(
            appearance.copyWith(mapDepthOverlay: on),
          ),
        ),
      ],
    );
  }
}
