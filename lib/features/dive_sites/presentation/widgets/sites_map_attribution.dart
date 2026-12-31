import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';

/// The credits of a Sites map: its tiles and overlays, and the surveys of the
/// lakes [LakeOutlineLayer] marks in view (issue #6183). Clear of the page's
/// floating button.
class SitesMapAttribution extends ConsumerWidget {
  const SitesMapAttribution({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locator = ref.watch(lakeMapUsableProvider)
        ? ref.watch(lakeLocatorProvider).value
        : null;
    return MapAttribution(
      credits: locator == null
          ? const []
          : LakeOutlineLayer.creditsIn(locator, MapCamera.of(context)),
      clearOfFab: true,
    );
  }
}
