import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

/// Wraps a header's trailing widget so it yields space instead of starving the
/// title.
///
/// Laid out plainly, a trailing widget is inflexible: [Row] gives it its full
/// natural width first and leaves the title whatever remains, which can be
/// nothing at all once a card is only half a pane wide (the side-by-side
/// section pairs on the dive detail page). Making it [Flexible] caps it at
/// half the free space; the [Align] keeps it flush right whenever it fits
/// inside that cap, so nothing moves on a full-width card.
Widget _flexibleTrailing(Widget trailing) {
  return Flexible(
    child: Align(alignment: Alignment.centerRight, child: trailing),
  );
}

/// A collapsible section widget that wraps content with an expandable header.
///
/// When collapsed, shows only the header bar. When expanded, shows the
/// full child content. Typically used to wrap Card widgets.
class CollapsibleSection extends StatelessWidget {
  /// The section title
  final String title;

  /// Leading icon for the header
  final IconData icon;

  /// Color for the icon (defaults to primary color)
  final Color? iconColor;

  /// Optional trailing widget (e.g., status badge)
  final Widget? trailing;

  /// Optional actions shown in the header, left of the chevron, in both the
  /// expanded and the collapsed state (a menu button, say). Unlike
  /// [trailing], which is a collapsed-only summary, this stays put so an
  /// action is reachable without expanding the section first. The header's
  /// vertical padding shrinks to make room for a compact button so the
  /// header keeps its height.
  final Widget? headerActions;

  /// Optional subtitle text
  final String? subtitle;

  /// Whether the section is expanded
  final bool isExpanded;

  /// Callback when the expand/collapse is toggled
  final ValueChanged<bool> onToggle;

  /// The content to show when expanded
  final Widget child;

  /// What the section's info icon explains; null shows no icon. The icon
  /// sits immediately before the expand arrow.
  final InfoContentBuilder? info;

  /// The card's margin; null takes the theme's, as every other card on the
  /// dive page does. A host that lines the card up with content of its own
  /// passes [EdgeInsets.zero].
  final EdgeInsetsGeometry? margin;

  const CollapsibleSection({
    super.key,
    required this.title,
    required this.icon,
    this.iconColor,
    this.trailing,
    this.headerActions,
    this.subtitle,
    required this.isExpanded,
    required this.onToggle,
    required this.child,
    this.info,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // The theme's margin unless the host sets one, as every other card on
    // the page takes, so the edges line up down the page (issue #5242).
    return Card(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Collapsible header (always visible)
          Semantics(
            button: true,
            label: isExpanded
                ? context.l10n.diveLog_collapsible_semantics_collapse(title)
                : context.l10n.diveLog_collapsible_semantics_expand(title),
            child: InkWell(
              onTap: () => onToggle(!isExpanded),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: Spacing.s16,
                  vertical: headerActions != null ? Spacing.s8 : Spacing.s16,
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: iconColor ?? colorScheme.primary,
                    ),
                    const SizedBox(width: Spacing.s8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (subtitle != null && !isExpanded)
                            Text(
                              subtitle!,
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null && !isExpanded) ...[
                      _flexibleTrailing(trailing!),
                      const SizedBox(width: Spacing.s8),
                    ],
                    if (headerActions != null) ...[
                      headerActions!,
                      const SizedBox(width: Spacing.s4),
                    ],
                    // The arrow takes the corner; the icon sits just
                    // before it, clear of it.
                    if (info case final builder?)
                      HeaderInfoButton(
                        title: title,
                        content: builder,
                        endGap: Spacing.s16,
                      ),
                    AnimatedRotation(
                      turns: isExpanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.expand_more,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Expandable content
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: child,
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
            sizeCurve: Curves.easeInOut,
          ),
        ],
      ),
    );
  }
}

/// A variant of CollapsibleSection that replaces the child's Card
/// with the collapsible header, avoiding nested cards.
///
/// Use this when wrapping widgets that already have their own Card.
class CollapsibleCardSection extends StatelessWidget {
  /// The section title
  final String title;

  /// Leading icon for the header
  final IconData icon;

  /// Color for the icon (defaults to primary color)
  final Color? iconColor;

  /// Optional trailing widget that is always shown (both collapsed and expanded)
  final Widget? trailing;

  /// Optional trailing widget shown only when collapsed
  final Widget? collapsedTrailing;

  /// Optional subtitle shown when collapsed
  final String? collapsedSubtitle;

  /// Whether the section is expanded
  final bool isExpanded;

  /// Callback when the expand/collapse is toggled
  final ValueChanged<bool> onToggle;

  /// The content to show when expanded (this replaces the child's Card wrapper)
  final Widget Function(BuildContext context) contentBuilder;

  /// What the section's info icon explains; null shows no icon. The icon
  /// sits immediately before the expand arrow.
  final InfoContentBuilder? info;

  const CollapsibleCardSection({
    super.key,
    required this.title,
    required this.icon,
    this.iconColor,
    this.trailing,
    this.collapsedTrailing,
    this.collapsedSubtitle,
    required this.isExpanded,
    required this.onToggle,
    required this.contentBuilder,
    this.info,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header row (always visible, clickable)
          Semantics(
            button: true,
            label: isExpanded
                ? context.l10n.diveLog_collapsible_semantics_collapse(title)
                : context.l10n.diveLog_collapsible_semantics_expand(title),
            child: InkWell(
              onTap: () => onToggle(!isExpanded),
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: iconColor ?? colorScheme.primary,
                    ),
                    const SizedBox(width: Spacing.s8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (collapsedSubtitle != null && !isExpanded)
                            Text(
                              collapsedSubtitle!,
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Show collapsed-only trailing when collapsed
                    if (collapsedTrailing != null && !isExpanded) ...[
                      collapsedTrailing!,
                      const SizedBox(width: Spacing.s8),
                    ],
                    // Always show the trailing widget
                    if (trailing != null) ...[
                      _flexibleTrailing(trailing!),
                      const SizedBox(width: Spacing.s8),
                    ],
                    // The arrow takes the corner; the icon sits just
                    // before it, clear of it.
                    if (info case final builder?)
                      HeaderInfoButton(
                        title: title,
                        content: builder,
                        endGap: Spacing.s16,
                      ),
                    AnimatedRotation(
                      turns: isExpanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.expand_more,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Expandable content
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: contentBuilder(context),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
            sizeCurve: Curves.easeInOut,
          ),
        ],
      ),
    );
  }
}
