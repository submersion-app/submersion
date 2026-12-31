import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_handle.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_provider.dart';

/// Folds [child], the overlay switches below a 3D terrain view, away under a
/// grip, so the terrain gets their room. On a phone they start folded; the
/// choice is remembered on the device, for every terrain view.
class FoldingOverlayBar extends ConsumerWidget {
  const FoldingOverlayBar({
    super.key,
    this.insideScrollingPage = false,
    required this.child,
  });

  /// Leaves a swipe over the grip to the page around it.
  final bool insideScrollingPage;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The shorter side, so a phone held sideways counts as one.
    final open =
        ref.watch(overlayBarOpenProvider) ??
        MediaQuery.sizeOf(context).shortestSide >= 600;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OverlayBarHandle(
          open: open,
          swipes: !insideScrollingPage,
          onChanged: (open) => unawaited(
            ref.read(overlayBarOpenProvider.notifier).setOpen(open),
          ),
        ),
        if (open) child,
      ],
    );
  }
}
