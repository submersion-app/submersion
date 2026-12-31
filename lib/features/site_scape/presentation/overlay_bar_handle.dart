import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The grip above the overlay buttons of a 3D terrain view: a tap folds them
/// away or brings them back, and so does a swipe down or up.
class OverlayBarHandle extends StatefulWidget {
  const OverlayBarHandle({
    super.key,
    required this.open,
    required this.onChanged,
    this.swipes = true,
  });

  final bool open;
  final ValueChanged<bool> onChanged;

  /// False inside a scrolling page, whose swipes this must not take.
  final bool swipes;

  @override
  State<OverlayBarHandle> createState() => _OverlayBarHandleState();
}

class _OverlayBarHandleState extends State<OverlayBarHandle> {
  /// How far a finger has to travel for a swipe.
  static const double _swipe = 12;

  double _dragged = 0;

  /// Whether this swipe has done its part: it acts once, however the finger
  /// moves on.
  bool _acted = false;

  void _onDragStart(DragStartDetails details) {
    _dragged = 0;
    _acted = false;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dragged += details.delta.dy;
    if (_acted || _dragged.abs() < _swipe) return;
    _acted = true;
    final open = _dragged < 0;
    if (open != widget.open) widget.onChanged(open);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final l10n = context.l10n;
    return Tooltip(
      message: widget.open
          ? l10n.dive3d_overlayBar_hide
          : l10n.dive3d_overlayBar_show,
      child: Semantics(
        button: true,
        expanded: widget.open,
        child: GestureDetector(
          onVerticalDragStart: widget.swipes ? _onDragStart : null,
          onVerticalDragUpdate: widget.swipes ? _onDragUpdate : null,
          child: InkWell(
            onTap: () => widget.onChanged(!widget.open),
            child: SizedBox(
              width: double.infinity,
              height: 32,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                  ),
                  Icon(
                    widget.open
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_up,
                    size: 20,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
