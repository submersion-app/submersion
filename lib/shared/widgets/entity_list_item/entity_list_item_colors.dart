import 'package:flutter/material.dart';

/// The text and accent colours of the [EntityListItem] around a slot.
///
/// The row publishes them so a feature's slot content (a location with its
/// flag, a chip, a badge) can match the title, subtitle and stats, including
/// over a photo, map or attribute colour, where the theme's own colours would
/// not read.
class EntityListItemColors extends InheritedWidget {
  const EntityListItemColors({
    super.key,
    required this.primaryText,
    required this.secondaryText,
    required this.accent,
    required super.child,
  });

  /// The title's colour.
  final Color primaryText;

  /// The subtitle's colour, and other quiet text.
  final Color secondaryText;

  /// The stats' colour: the feature accent, or what reads on the row's fill.
  final Color accent;

  /// The colours of the nearest row, or null outside one.
  static EntityListItemColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EntityListItemColors>();

  /// The colours of the nearest row. Outside a row, the theme's own.
  static EntityListItemColors of(BuildContext context) {
    final found = maybeOf(context);
    if (found != null) return found;
    final scheme = Theme.of(context).colorScheme;
    return EntityListItemColors(
      primaryText: scheme.onSurface,
      secondaryText: scheme.onSurfaceVariant,
      accent: scheme.primary,
      child: const SizedBox.shrink(),
    );
  }

  @override
  bool updateShouldNotify(EntityListItemColors oldWidget) =>
      primaryText != oldWidget.primaryText ||
      secondaryText != oldWidget.secondaryText ||
      accent != oldWidget.accent;
}
