import 'package:flutter/material.dart';

/// The Synology Photos app icon, sized like an [Icon] (the ambient
/// [IconTheme], or [size]), so a shared album is recognised as Synology's
/// wherever the app lists it (issue #5984). Decoration only; the row that
/// holds it carries the label.
///
/// Drawn in its own colours: a disabled row passes [enabled] false to fade
/// it as a disabled [Icon] fades.
class SynologyPhotosLogo extends StatelessWidget {
  const SynologyPhotosLogo({super.key, this.size, this.enabled = true});

  final double? size;
  final bool enabled;

  static const String asset = 'assets/connectors/synology_photos.png';

  /// The opacity Material gives a disabled control's content.
  static const double _disabledOpacity = 0.38;

  @override
  Widget build(BuildContext context) {
    final side = size ?? IconTheme.of(context).size ?? 24;
    final logo = Image.asset(
      asset,
      width: side,
      height: side,
      filterQuality: FilterQuality.medium,
      // A missing asset must not take the row down with it.
      errorBuilder: (_, _, _) => SizedBox.square(dimension: side),
    );
    return ExcludeSemantics(
      child: enabled ? logo : Opacity(opacity: _disabledOpacity, child: logo),
    );
  }
}
