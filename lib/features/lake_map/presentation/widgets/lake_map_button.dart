import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the list of lakes in the 3D lake map; nothing where the build does
/// not offer the lake map (flag off, or a browser).
class LakeMapButton extends StatelessWidget {
  const LakeMapButton({super.key, this.iconSize});

  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    if (!lakeMapOffered) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('lakeMapButton'),
      icon: Icon(Icons.view_in_ar, size: iconSize),
      tooltip: context.l10n.lakeMap_action_open,
      onPressed: () => context.push('/sites/lakes'),
    );
  }
}
