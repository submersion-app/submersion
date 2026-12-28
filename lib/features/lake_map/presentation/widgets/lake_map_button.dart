import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the list of lakes in the 3D lake map; nothing where that cannot be
/// shown (flag off, a browser, or a device without Flutter GPU).
class LakeMapButton extends ConsumerWidget {
  const LakeMapButton({super.key, this.iconSize});

  final double? iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(lakeMapUsableProvider)) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('lakeMapButton'),
      icon: Icon(Icons.view_in_ar, size: iconSize),
      tooltip: context.l10n.lakeMap_action_open,
      onPressed: () => context.push('/sites/lakes'),
    );
  }
}
