import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Design tokens for the shared form system. Values match the header-in-card
/// design-freeze mockup (docs/design/specs/assets/
/// 2026-07-17-edit-form-chrome-redesign-mockup.html); tune here, never inline.
abstract final class FormStyle {
  /// Corner radius of section groups and collapsed bars.
  static const double groupRadius = 13;

  /// Horizontal inset of a row's content: the 14 of [rowPadding]. Captions,
  /// overlines and inline inputs use it so their text lines up with the row
  /// labels above and below them.
  static const double rowInset = 14;

  /// Padding inside a label/value row.
  static const EdgeInsets rowPadding = EdgeInsets.symmetric(
    horizontal: rowInset,
    vertical: 11,
  );

  /// Side of the square tap target behind a row's clear (X) affordance.
  ///
  /// 26 is what the row can give away for free: a rating row's star buttons
  /// are already 26 tall, so the clear target fills that band without moving
  /// the row's 48px height. Going to Material's full 48 would push every row
  /// carrying a clear icon to 66, and growing the target sideways instead
  /// would overlap the fifth star's own target.
  static const double clearTapTarget = 26;

  /// Vertical gap between input fields stacked in one row. Room for the
  /// floating label of the field below, which sits across its top border.
  static const double fieldGap = 12;

  /// Vertical gap between consecutive sections.
  static const double sectionGap = 14;

  /// Horizontal page padding around the whole form.
  static const EdgeInsets pagePadding = EdgeInsets.all(Spacing.s16);

  /// Tonal background of group surfaces and collapsed bars.
  static Color groupColor(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerLow;

  /// Hairline divider color between rows.
  static Color dividerColor(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant;

  /// Padding of the header row inside a section card.
  static const EdgeInsets headerPadding = EdgeInsets.symmetric(
    horizontal: rowInset,
    vertical: Spacing.s12,
  );

  /// Gap between a section header's icon and its title.
  static const double headerIconGap = 10;

  /// Space above an overline, between it and the rows it follows.
  static const double overlineTopGap = 10;

  /// Section title inside the card header.
  static TextStyle sectionTitleStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.titleMedium!.copyWith(
      fontSize: 15.5,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
  }

  /// Sub-header overline inside a section body (TANKS, EQUIPMENT, WEATHER).
  static TextStyle overlineStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelSmall!.copyWith(
      fontSize: 10.5,
      letterSpacing: 0.9,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  /// Hairline border around section cards (light-theme discernibility).
  static Color cardBorderColor(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant;

  /// Fainter color for empty-invitation text in a collapsed header.
  static Color invitationColor(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.7);
}
