import 'package:flutter/material.dart';

import 'package:submersion/features/media/presentation/widgets/immich_logo.dart';

/// Immich's logo with a magnifier badge: the "scan Immich" action.
///
/// Sized like an [Icon] (the ambient [IconTheme], or [size]). Decoration
/// only; the button that holds it carries the label.
class ImmichScanIcon extends StatelessWidget {
  const ImmichScanIcon({super.key, this.size});

  final double? size;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final side = size ?? iconTheme.size ?? 24;
    final badge = side * 0.5;
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: side,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: ImmichLogo(size: side)),
            Positioned(
              right: -badge * 0.2,
              bottom: -badge * 0.2,
              child: Container(
                width: badge,
                height: badge,
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.search,
                  size: badge * 0.85,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
