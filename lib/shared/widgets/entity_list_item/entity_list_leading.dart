import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The outline of a row's leading picture: a circle for people and icons, a
/// rounded square for logos and photos (issue #5542).
enum EntityListLeadingShape { circle, roundedSquare }

/// What a row shows at its start. The row sizes it by its mode and wraps it
/// in the selection checkbox; the feature only says what goes inside.
class EntityListLeading {
  const EntityListLeading({
    required this.child,
    this.shape = EntityListLeadingShape.circle,
    this.fill,
    this.foreground,
    this.badge,
  });

  /// A photo or logo filling the box, a rounded square by default.
  EntityListLeading.image(
    ImageProvider image, {
    this.shape = EntityListLeadingShape.roundedSquare,
  }) : child = Image(image: image, fit: BoxFit.cover),
       fill = Colors.transparent,
       foreground = null,
       badge = null;

  /// The test handle on the leading box.
  static const Key boxKey = ValueKey('entity_list_leading_box');

  /// An icon, initials or picture, drawn centred in the box.
  final Widget child;

  final EntityListLeadingShape shape;

  /// The box's fill. Null takes the feature accent at a low alpha, or the
  /// theme's primary container when accents are off.
  final Color? fill;

  /// The colour of an icon or text in the box. Null takes the feature accent,
  /// or the colour that reads on the primary container.
  final Color? foreground;

  /// A small mark on the box's lower end corner, overlapping its edge, such
  /// as a buddy's country flag.
  final Widget? badge;

  /// How far a [badge] reaches past the box's end and bottom edges.
  static const double badgeEndOverhang = 4;
  static const double badgeBottomOverhang = 2;
}

/// Draws an [EntityListLeading] at [size].
class EntityListLeadingBox extends StatelessWidget {
  const EntityListLeadingBox({
    super.key,
    required this.leading,
    required this.size,
    required this.iconSize,
    required this.accent,
    required this.accentAlpha,
    required this.compact,
  });

  final EntityListLeading leading;

  /// Compact rows take the smaller label role for initials and numbers.
  final bool compact;
  final double size;
  final double iconSize;

  /// The feature accent, or null when accents are off.
  final Color? accent;
  final double accentAlpha;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill =
        leading.fill ??
        accent?.withValues(alpha: accentAlpha) ??
        scheme.primaryContainer;
    final foreground =
        leading.foreground ?? accent ?? scheme.onPrimaryContainer;
    final isCircle = leading.shape == EntityListLeadingShape.circle;
    final box = Container(
      key: EntityListLeading.boxKey,
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fill,
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(Radii.r8),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: foreground, size: iconSize),
        child: DefaultTextStyle.merge(
          style:
              (compact
                      ? theme.textTheme.labelMedium
                      : theme.textTheme.labelLarge)
                  ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
          maxLines: 1,
          child: leading.child,
        ),
      ),
    );
    final badge = leading.badge;
    if (badge == null) return box;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          box,
          PositionedDirectional(
            end: -EntityListLeading.badgeEndOverhang,
            bottom: -EntityListLeading.badgeBottomOverhang,
            child: badge,
          ),
        ],
      ),
    );
  }
}
