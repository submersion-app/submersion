import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:jovial_svg/jovial_svg.dart';

/// Immich's logo, sized like an [Icon] (the ambient [IconTheme], or
/// [size]). Decoration only; the row or button that holds it carries the
/// label.
///
/// Drawn in its own colours: a disabled row passes [enabled] false to fade
/// it as a disabled [Icon] fades.
class ImmichLogo extends StatelessWidget {
  const ImmichLogo({super.key, this.size, this.enabled = true});

  final double? size;
  final bool enabled;

  static const String asset = 'assets/connectors/immich_logo.svg';

  /// The opacity Material gives a disabled control's content.
  static const double _disabledOpacity = 0.38;

  @override
  Widget build(BuildContext context) {
    final side = size ?? IconTheme.of(context).size ?? 24;
    final logo = SizedBox.square(
      dimension: side,
      child: ScalableImageWidget.fromSISource(
        si: ScalableImageSource.fromSvg(rootBundle, asset),
        onLoading: (_) => const SizedBox.shrink(),
      ),
    );
    return ExcludeSemantics(
      child: enabled ? logo : Opacity(opacity: _disabledOpacity, child: logo),
    );
  }
}
