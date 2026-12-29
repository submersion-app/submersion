import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_tracker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_compass.dart';

/// Draws what is known about [spot]; [onClose] is null for the one under the
/// mouse pointer, which goes away by itself.
typedef LakeSpotBuilder =
    Widget Function(BuildContext context, LakeSpot spot, VoidCallback? onClose);

/// The tapped spot of [spots], a dot with its read-out, and the read-out of
/// the spot under the mouse pointer, over the scene.
class LakeSpotLayer extends StatelessWidget {
  const LakeSpotLayer({super.key, required this.spots, required this.builder});

  final LakeSpotTracker spots;
  final LakeSpotBuilder builder;

  static const double _dotSize = 14;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The compass with the credit below it, whose text may wrap.
    final corner = Size(
      LakeCompass.size + Spacing.s8,
      LakeCompass.size +
          Spacing.s16 +
          MediaQuery.textScalerOf(context).scale(64),
    );
    final direction = Directionality.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder(
          valueListenable: spots.pinned,
          builder: (context, pinned, _) => pinned == null
              ? const SizedBox.shrink()
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: pinned.at.dx - _dotSize / 2,
                      top: pinned.at.dy - _dotSize / 2,
                      child: IgnorePointer(
                        child: Container(
                          key: const ValueKey('lakeSpotDot'),
                          width: _dotSize,
                          height: _dotSize,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.onPrimary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    CustomSingleChildLayout(
                      delegate: _BesideSpot(pinned.at, corner, direction),
                      child: builder(
                        context,
                        pinned.spot,
                        () => spots.spot.value = null,
                      ),
                    ),
                  ],
                ),
        ),
        IgnorePointer(
          child: ValueListenableBuilder(
            valueListenable: spots.hovered,
            builder: (context, hovered, _) => hovered == null
                ? const SizedBox.shrink()
                : CustomSingleChildLayout(
                    delegate: _BesideSpot(hovered.at, corner, direction),
                    child: builder(context, hovered.spot, null),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Puts a read-out over its spot, or under it where there is no room, and
/// keeps it inside the view.
class _BesideSpot extends SingleChildLayoutDelegate {
  const _BesideSpot(this.spot, this.corner, this.direction);

  final Offset spot;

  /// The part of the view the compass is in, at the bottom where a line of
  /// text starts: it takes taps meant for a read-out under it.
  final Size corner;
  final TextDirection direction;

  static const double _gap = Spacing.s16;
  static const double _margin = Spacing.s8;

  /// The strip at the top where the hosts have their buttons, which would
  /// cover the one that closes the read-out.
  static const double _buttons = 72;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size child) {
    final above = spot.dy - _gap - child.height, below = spot.dy + _gap;
    final fitsBelow = below + child.height + _margin <= size.height;
    final top = above >= (fitsBelow ? _buttons : _margin) ? above : below;
    double within(double value, double room) =>
        room <= _margin ? _margin : value.clamp(_margin, room);
    final x = within(
      spot.dx - child.width / 2,
      size.width - child.width - _margin,
    );
    final y = within(top, size.height - child.height - _margin);
    final free = size.height - corner.height - child.height;
    // Where the read-out is just beside the compass.
    final beside = switch (direction) {
      TextDirection.ltr => corner.width,
      TextDirection.rtl => size.width - corner.width - child.width,
    };
    final clear = switch (direction) {
      TextDirection.ltr => x >= beside,
      TextDirection.rtl => x <= beside,
    };
    if (clear || y <= free) return Offset(x, y);
    // Beside the compass, or above it where the view is too narrow.
    final fitsBeside = corner.width + child.width + _margin <= size.width;
    return fitsBeside ? Offset(beside, y) : Offset(x, within(free, y));
  }

  @override
  bool shouldRelayout(_BesideSpot old) =>
      old.spot != spot || old.corner != corner || old.direction != direction;
}
