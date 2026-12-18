import 'package:flutter/material.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/presentation/widgets/map_style_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The basemap icons at the end of each radio row.
const double _basemapIconSize = 20;

/// One radio row per basemap, bound to the diver's synced map style, shared
/// by the map layers menu and the Insights map's layers panel so both show
/// the same choice.
class BasemapRadioList extends ConsumerWidget {
  const BasemapRadioList({super.key, this.dense = true});

  /// Dense rows, as the layers menu wants. False leaves the rows at the
  /// list tile theme's text size, for a panel with its own type scale.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(settingsProvider.select((s) => s.mapStyle));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final style in MapStyle.values)
          ListTile(
            key: ValueKey('map_layers_basemap_${style.name}'),
            dense: dense,
            selected: style == current,
            leading: Icon(
              style == current
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text(style.label(l10n)),
            trailing: Icon(style.icon, size: _basemapIconSize),
            onTap: () => ref.read(settingsProvider.notifier).setMapStyle(style),
          ),
      ],
    );
  }
}
